---
name: Ruby
executable: "ruby"
platform: macos
kind: tool
developer: Ruby core team
reports:
  - pr: 1213
    date: 2026-12-30
    perry: "1eef7d13"
    platform: macos
    cpu: x86_64
    app_version: "4.0.10"
    hardware: AMD EPYC 9V74 VM
    os: Debian 13
    env:
      - "RUBYLIB=<x64>/lib/ruby/4.0.0:<x64>/lib/ruby/4.0.0/x86_64-darwin24"
      - "GEM_HOME=<x64>/lib/ruby/gems/4.0.0"
      - "DYLD_LIBRARY_PATH=<x64>/lib:<deps>/lib"
      - "PERRY_TMP=<writable temporary directory>"
    level: 4
    source: body
    notes: Unix socket pairs, threaded TCP over loopback, UTF-8 CSV, YAML, compressed JSON and local Bundler resolution work. Remote gem installs remain untested.
---

Extract the [Intel macOS archive](https://github.com/ruby/ruby-builder/releases/download/ruby-4.0.10/ruby-4.0.10-darwin-x64.tar.gz).
The build references the original runner’s installation directories.
Set the paths above to the extracted x64 folder and a prefix containing
the conda-forge osx-64 libraries from GMP 6.3.0, YAML 0.2.7 and
OpenSSL 3.5.10. Use a UTF-8 locale.

From the Perry checkout, with `ruby_root` pointing to the x64 folder, run

```sh
perry "$ruby_root/bin/ruby" Scripts/test-ruby.rb
```

Loading the socket extension previously aborted on `_memmem`. The test now
round-trips two UTF-8 records through a YAML file, transfers binary data
through a Unix socket pair and receives a reply from a local TCP server
running on a second thread.

RubyGems listed 84 installed gems. With a Gemfile requesting csv, Bundler
4.0.20 resolved the installed csv 3.3.5 using `install --local` and
`bundle check` passed. Networking was isolated. No external server or
native extension build was tested.
