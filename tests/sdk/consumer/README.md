# Clean candidate archive consumer

Copy this directory outside the developer checkout, extract the pinned candidate
source archive into `sdk/`, and extract the matching vendor archive into
`vendor/`. Put Cargo's vendored-source config in `.cargo/config.toml`, using the
relative directory `vendor`. Generate a lockfile once, then build/run again with
`cargo run --locked --offline`. Keep Cargo.lock and source/vendor hashes as evidence.
The same clean inputs run natively on x86_64 and development Thor aarch64.

This uses a relative **candidate source archive** dependency to verify packaging
and public exports. It is not a registry/public Git installation test, uses no
private Git service, and does not claim the unpublished candidate SHA is publicly
fetchable. Once the exact SHA is accessible upstream, replace the dependency with
`operator-xr = { git = "https://github.com/lovemoon-ai/operator.git", rev = "SHA" }`,
regenerate the lockfile from that real public source, and repeat `--locked` builds
on both architectures before migrating the downstream source.
