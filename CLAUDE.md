# PhotoDoor

Project notes (build, structure, Picsart API, rules) are in AGENTS.md:

@AGENTS.md

## Working with the owner
- Reply in plain everyday Arabic, in short separate lines. No long paragraphs.
- He is not a programmer. Say what changed and what he should do, nothing more.
- Do not keep asking him questions. Decide, do it, then report.
- After each change: push to `main`, wait for the GitHub workflow, look at the screenshots in `dist/shots/`,
  and only then tell him the new `PhotoDoor.ipa` is ready in the `dist` branch.
- Each new install asks him for photo permission again, so group changes into one version.
