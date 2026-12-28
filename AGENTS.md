# AGENTS.md: senro

Guidance for any agent working in this repository. senro is a web framework for
[kanso](https://github.com/kanso-lang/kanso), in the tradition of Rails.
`README.md` documents it, and `PRINCIPLES.md` says what a design decision here
is judged by. Read the principles before designing anything:

@[PRINCIPLES](PRINCIPLES.md)

How the work is run (the tracker, merging, the writing voice, a failing spec
before every fix) is written once, in kanso's `AGENTS.md` and `.agents/rules/`.
Those rules hold here too. Clone kanso and read them. What follows is senro's
own. What is unfinished across the repositories is in kanso's
`design/handoff.md`, while that file exists. Issues are filed in
kanso-lang/kanso or here, and both are read.

## Rules

- **senro's design is the agent's to make (kanso#2280).** Names, API and
  conventions are decided from the principles, with no question per decision,
  until Clay reviews the whole. Clay: "when you think it's gorgeous, only then
  do i step in and take the 5000 ft view and dictate any major rewrites." A
  question about kanso the language is decided as kanso's `AGENTS.md` says.
- **No `for` loops (kanso#2395).** A template walks a collection with `each`,
  `map` and their kin.
- **An app goes through its models (kanso#2394).** App code, the examples and
  what the generator writes hold no SQL and no `pg/query`. A read or a write the
  models cannot express is a gap in senro, fixed here.
- **A list that a page redraws gives each item a key**, as React's lists do.
- **senro ships as releases.** An app gets senro with `kanso install`, which
  resolves the highest `vX.Y.Z` tag. `VERSION` names the release, and the
  release workflow tags the main commit that first carries a version. A change
  to what an app writes or runs raises `VERSION` in the same pull request: the
  minor when an app must change to follow, the patch otherwise. Then kanso's
  `docs/senro/senro-version`, which its guides are built from, moves to the new
  tag.
- **`.kanso-version` moves in a pull request of its own**, so a failure is the
  compiler's or senro's and not both.
- **Never commit a `runtime.wasm`** that a build leaves in an example.

## Testing

```
sh .agents/setup.sh                                  # once on a new machine
KANSO=~/kanso-pinned/target/release/kanso SENRO_NO_DB=1 sh spec.sh
```

`setup.sh` builds the compiler `.kanso-version` names in `~/kanso-pinned`.
`SENRO_NO_DB=1` leaves out the specs that need Postgres. The full run wants a
Postgres 16 on port 54329 that trusts local logins and serves TLS with the
certificate in `spec/tls`, Playwright with Chromium and Firefox, and moto's S3
server. `.github/workflows/ci.yml` sets each of them up, and CI's run is the one
that decides. `SPEC_WRITE=1` rewrites the goldens: read the diff before keeping
it.
