# Helping with Sift

**Not a programmer?** The best help is one honest report: try Sift on a copy of a shoot and [tell us](https://github.com/dashaansinghvi/sift/issues/new/choose) where you got stuck. Please don't attach photos of people who haven't agreed to it.

**If Sift ever loses or changes a photo**, report it with the title "Photo lost". That goes before everything else.

## Code

- Open an issue first for anything bigger than a small fix, so nobody works for nothing.
- `./build.sh` builds the app and `./build.sh test` builds the tests. Only Apple's command line tools are needed. The README says how to run them.
- Only `Sources/Disk.swift` may change files. The test build stops if another file tries.
- A fix comes with a test that fails without it.
- No network code, no AI picking, no new dependencies.
- AI tools are fine. Read, run and understand what you send, and say what you tested by hand.

Good places to start: issues marked [good first issue](https://github.com/dashaansinghvi/sift/labels/good%20first%20issue).

Your code comes in under the same MIT license as the rest.
