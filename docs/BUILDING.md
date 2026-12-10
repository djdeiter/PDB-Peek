# Building from source

Requires Xcode 15 or later with its command-line tools.

```bash
git clone https://github.com/djdeiter/PDB-Peek.git
cd PDB-Peek
./scripts/build.sh          # runs the tests, builds a universal app, writes dist/PDB Peek.app
swift test
```

The local build is ad-hoc signed and meant for testing.
