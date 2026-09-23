# Flow reference files

One file per stage, describing the screens that stage touches: what is on
them, what the cook can do, every state, and the exact copy.

These are generated once from the design project, with the prompt in
`../00-README.md`, and then read and corrected by hand. A stage doc says what
to build. A flow file says what it should look like and say.

They are reference, not truth. Where a flow file and the shipped app disagree,
the app is what people use, so fix the flow file or raise the difference.
