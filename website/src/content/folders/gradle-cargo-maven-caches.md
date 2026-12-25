---
title: "Can I delete ~/.gradle, ~/.cargo and ~/.m2? What each one holds"
description: Mostly yes. The Gradle, Cargo and Maven download caches rebuild on the next build, but ~/.cargo/bin holds tools you installed. Here is what each folder is.
date: 2026-12-18
path: ~/.gradle, ~/.cargo, ~/.m2
safe: The caches inside them, yes. Not ~/.cargo/bin, and not config files such as ~/.m2/settings.xml or Gradle init scripts.
comesBack: Dependencies download again on the next build, so the first build after is slow and needs the network.
lightmac: The app's Clean takes the Gradle, Maven and Cargo caches, recently used ones too. A shared CARGO_TARGET_DIR is always your call.
---

Mostly yes. `~/.gradle`, `~/.cargo` and `~/.m2` each hold a download cache that the build tool fills again on the next build. Each also holds something that is not a cache: Cargo's `bin` folder has programs you installed, and Maven's `settings.xml` and Gradle's init scripts are configuration. Delete the cache folders, not the whole directory.

## What is in ~/.gradle?

This is the Gradle user home, and the [Gradle documentation](https://docs.gradle.org/current/userguide/directory_layout.html) says `GRADLE_USER_HOME` can move it. It holds:

| Folder | What it is |
| --- | --- |
| `caches` | Downloaded dependencies and other caches |
| `wrapper/dists` | Gradle versions downloaded by project wrappers |
| `jdks` | JDKs downloaded for toolchains |
| `daemon` | Daemon registry and logs |
| `init.d` | Your global init scripts. Keep it. |
| `gradle.properties` | Your global settings, often with credentials. Keep it. |

Gradle already cleans up. Per its docs, unused released wrapper versions are kept for 30 days and snapshot versions for 7, and the dependency cache drops artifacts unused for more than 30 days. The cleanup runs in the background when the daemon stops, at most once every 24 hours. You change the retention in an init script under `init.d`, for example `cache-settings.init.gradle.kts`, with settings such as `releasedWrappers.setRemoveUnusedEntriesAfterDays(...)`, and `cleanup = Cleanup.DISABLED` turns it off. Gradle says cache cleanup can only be configured through init scripts. After a manual clear, a build run with `--offline` fails if a module is not cached.

## What is in ~/.cargo?

Cargo's [home folder](https://doc.rust-lang.org/cargo/guide/cargo-home.html) holds:

| Folder | What it is |
| --- | --- |
| `bin` | Programs installed with `cargo install` or `rustup`. Not a cache. |
| `config.toml`, `credentials.toml` | Your Cargo settings and registry tokens. Keep them. |
| `registry/index` | Metadata for the crates in a registry |
| `registry/cache` | Downloaded `.crate` archives |
| `registry/src` | Those archives, unpacked |
| `git/db`, `git/checkouts` | Git dependencies |

The Cargo book says you can in theory remove any part of the cache, and Cargo will restore sources by unpacking an archive, checking out a repo or downloading again. Cargo also cleans by itself. It tracks use of the global cache and deletes downloaded files not used for 3 months and files it can regenerate without the network after 1 month. That check runs at most once a day by default, and `cache.auto-clean-frequency` (or `CARGO_CACHE_AUTO_CLEAN_FREQUENCY`) changes it. It does not run offline. Build output in a project's `target` folder is not tracked: `cargo clean` removes it, and `cargo clean -n` shows what that would delete.

## What is in ~/.m2?

Maven's local repository is `~/.m2/repository` by default, as [`localRepository`](https://maven.apache.org/settings.html) documents. Maven says it caches remote downloads and holds artifacts you built locally and have not released. Its guide says you need not manage it, "except clean it out if you are short on disk space". The catch is the second part. An artifact you built with `mvn install` and never published exists only there, so look before you delete the folder. Next to it, `~/.m2/settings.xml` and `settings-security.xml` hold your settings and encrypted passwords; they are not part of the repository and should stay.

For a narrower clear, the dependency plugin's [`purge-local-repository`](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html) goal removes the current project's dependencies from the local repository:

```
mvn dependency:purge-local-repository -DreResolve=false
```

By default it re-resolves them after deleting, and `-DreResolve=false` turns that off. Outside a project, `-DmanualInclude=group:artifact` names what to remove.

## How do I check sizes first?

These only read:

```
du -sh ~/.gradle ~/.cargo ~/.m2
```

Then `du -sh ~/.gradle/caches ~/.cargo/registry ~/.m2/repository` shows the parts that can go. None of these folders existed on the Mac we measured, so we have no size to quote.

## What LightMac does with these caches

The app's Clean takes `~/.gradle/caches`, `native`, `wrapper/dists` and `jdks`, Maven's `~/.m2/repository` and `wrapper/dists`, and Cargo's `registry` (cache, src, index) and `git`, recently used ones included. The `clm` command waits until they have been unused for 3 days. The exception is a `~/.m2/repository` that holds your own local builds (see below). Gradle daemon logs older than 7 days count as junk. A `CARGO_TARGET_DIR` shared between projects is always your call. It never touches `~/.cargo/bin`. Everything removed goes to the Trash, and Undo puts it back. See [What LightMac cleans](/en/safety/).

Maven's unreleased local builds are the one thing in these folders a download cannot replace. If `~/.m2/repository` holds anything put there by `mvn install` or `publishToMavenLocal`, LightMac puts the whole folder in review and never ticks it. If it holds only downloads, it goes like the other caches. Related: [npm, pnpm and Yarn caches](/en/folders/npm-pnpm-yarn-caches/) and [the Homebrew cache](/en/folders/homebrew-cache/). The wait for each is in [Mac developer files: what you can delete](/en/articles/what-developer-files-on-a-mac-come-back/).

## Sources

- Gradle, [Gradle User Home directory](https://docs.gradle.org/current/userguide/directory_layout.html) and [Dependency caching](https://docs.gradle.org/current/userguide/dependency_caching.html). Layout, retention defaults, init-script settings, `--offline`.
- Cargo, [Cargo Home](https://doc.rust-lang.org/cargo/guide/cargo-home.html), [Configuration: cache](https://doc.rust-lang.org/cargo/reference/config.html) and [cargo clean](https://doc.rust-lang.org/cargo/commands/cargo-clean.html). Folders, auto-clean ages and frequency.
- Maven, [Introduction to repositories](https://maven.apache.org/guides/introduction/introduction-to-repositories.html), [Settings](https://maven.apache.org/settings.html) and [dependency:purge-local-repository](https://maven.apache.org/plugins/maven-dependency-plugin/purge-local-repository-mojo.html).
