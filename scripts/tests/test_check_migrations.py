import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import check_migrations, watch_migration_deploy

IDENTITY = {"GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
            "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com"}


class DestructiveFindingsTests(unittest.TestCase):
    def test_flags_each_destructive_statement(self):
        cases = {
            "drop table recipes;": "drops a table",
            "alter table recipes drop column notes;": "drops a column",
            "drop schema kitchen_query cascade;": "drops a schema",
            "drop function public.old();": "drops a function",
            "truncate recipes;": "truncates a table",
            "alter table recipes alter column title type varchar(40);": "changes a column type",
            "alter table recipes alter column title set not null;": "adds NOT NULL to an existing column",
            "alter table recipes add constraint u unique (title);": "adds a unique or primary key constraint",
            "delete from recipes;": "deletes rows without WHERE",
            "update recipes set title = 'x';": "updates rows without WHERE",
        }
        for sql, label in cases.items():
            self.assertEqual(check_migrations.destructive_findings(sql), [label], sql)

    def test_optional_keywords_and_hidden_forms_are_flagged(self):
        cases = {
            "alter table recipes drop notes;": "drops a column",
            "alter table recipes alter title type text;": "changes a column type",
            "alter table recipes alter title set data type text;": "changes a column type",
            "alter table recipes alter title set not null;": "adds NOT NULL to an existing column",
            "create unique index recipes_title on recipes (title);": "adds a unique or primary key constraint",
            "do $$ begin delete from public.recipes; end $$;": "deletes rows without WHERE",
            "do $$ begin drop table public.recipes; end $$;": "drops a table",
            "update recipes set cover = (select c from x where x.id = 1);": "updates rows without WHERE",
            "with s as (select 1) delete from recipes;": "deletes rows without WHERE",
        }
        for sql, label in cases.items():
            self.assertIn(label, check_migrations.destructive_findings(sql), sql)

    def test_safe_alterations_pass(self):
        sql = """
        alter table recipes alter column title drop default;
        alter table recipes alter title drop not null;
        alter table recipes drop constraint recipes_title_key;
        alter table recipes add column notes text;
        """
        self.assertEqual(check_migrations.destructive_findings(sql), [])

    def test_additive_changes_pass(self):
        sql = """
        create table notes (id uuid primary key, body text not null);
        alter table recipes add column cover text unique, add column tag text;
        create index concurrently if not exists recipes_cover on recipes (cover);
        update recipes set cover = '' where cover is null;
        delete from notes where id is null;
        create function f() returns void language plpgsql as $body$ begin delete from notes; end $body$;
        -- drop table recipes;
        """
        self.assertEqual(check_migrations.destructive_findings(sql), [])


class MigrationDiffTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        environment = patch.dict(os.environ, IDENTITY)
        environment.start()
        self.addCleanup(environment.stop)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.repo)
        self.run_git("init", "--quiet", "-b", "main")
        self.write("20260101000000_first.sql", "create table a (id int);")
        self.commit("base")
        self.run_git("checkout", "--quiet", "-b", "topic")

    def run_git(self, *args):
        subprocess.run(["git", *args], check=True, capture_output=True)

    def write(self, name, sql):
        path = self.repo / "supabase" / "migrations" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(sql)

    def commit(self, message):
        self.run_git("add", "-A")
        self.run_git("commit", "--quiet", "-m", message)

    def problems(self):
        return check_migrations.check("main", "HEAD")

    def test_new_additive_migration_passes(self):
        self.write("20260102000000_second.sql", "alter table a add column b text;")
        self.commit("add")
        self.assertEqual(self.problems(), [])

    def test_editing_a_merged_migration_is_rejected(self):
        self.write("20260101000000_first.sql", "create table a (id int, extra int);")
        self.commit("edit")
        self.assertIn("already on main", self.problems()[0])

    def test_older_version_is_rejected(self):
        self.write("20251231000000_late.sql", "create table b (id int);")
        self.commit("late")
        self.assertIn("not newer", self.problems()[0])

    def test_destructive_migration_needs_the_marker(self):
        self.write("20260102000000_drop.sql", "drop table a;")
        self.commit("drop")
        self.assertIn("drops a table", self.problems()[0])
        self.write("20260102000000_drop.sql", "-- allow-destructive: table a is unused\ndrop table a;")
        self.commit("marked")
        self.assertEqual(self.problems(), [])


class WatchTests(unittest.TestCase):
    def run_entry(self, name, status, conclusion=None, run_id=1):
        return {"name": name, "status": status, "conclusion": conclusion, "id": run_id}

    def test_state_reads_the_supabase_check(self):
        check = watch_migration_deploy.CHECK_NAME
        self.assertEqual(watch_migration_deploy.state([]), "missing")
        self.assertEqual(watch_migration_deploy.state([self.run_entry(check, "in_progress")]), "pending")
        self.assertEqual(watch_migration_deploy.state([self.run_entry(check, "completed", "success")]), "success")
        self.assertEqual(watch_migration_deploy.state([self.run_entry(check, "completed", "failure")]), "failure")
        self.assertEqual(watch_migration_deploy.state([
            self.run_entry(check, "completed", "failure", 1), self.run_entry(check, "completed", "success", 2)]), "success")

    def test_watch_polls_until_done_and_times_out(self):
        check = watch_migration_deploy.CHECK_NAME
        answers = iter([[], [self.run_entry(check, "in_progress")], [self.run_entry(check, "completed", "success")]])
        with patch.object(watch_migration_deploy, "fetch", side_effect=lambda *_: next(answers)):
            self.assertEqual(watch_migration_deploy.watch("o/r", "sha", sleep=lambda _: None), "success")
        ticks = iter(range(0, 10_000, 400))
        with patch.object(watch_migration_deploy, "fetch", return_value=[]):
            self.assertEqual(watch_migration_deploy.watch("o/r", "sha", sleep=lambda _: None, clock=lambda: next(ticks)), "missing")


if __name__ == "__main__":
    unittest.main()
