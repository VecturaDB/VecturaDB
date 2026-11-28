<!-- Changed from the original Chroma file; see the git history for the changes and their authors. -->

# Release process

A release starts from a version tag on a commit of `main` whose CI passed: `vX.Y.Z`, or `vX.Y.Z-preview.N` for a preview. Any other tag stops the release workflow at its first job, before anything is published.

`.github/workflows/release.yml` then:

1. runs the whole CI with the version of the tag. The CLI binaries carry the version as written (`X.Y.Z-preview.N`); the wheels carry its PEP 440 form (`X.Y.ZrcN`).
2. Only if the CI passes, three jobs run in parallel:
   - the image `ghcr.io/vecturadb/vecturadb` for amd64 and arm64, tagged with the version without the `v` (`X.Y.Z-preview.N`), and with `preview` for a preview, `latest` otherwise;
   - the GitHub release, with the five CLI binaries, the five wheels and notes generated from the merged pull requests; a preview is a prerelease;
   - the wheels to PyPI with trusted publishing, in the environment `pypi`.
3. After the GitHub release, the npm packages with trusted publishing, in the environment `npm`: first the five packages of the CLI, one a platform, then `vecturadb`, once npm serves those five. A preview goes to the dist-tag `latest` while npm has only previews of `vecturadb`, to `preview` otherwise.

The image, the GitHub release and PyPI do not wait for each other. If a publishing job fails after another has published, do not reuse the tag: PyPI does not accept the same file twice. Fix the problem and release the next version. The npm job can be run again: it leaves the packages already on npm with the same contents and publishes the rest.

After a release, set `rust/cli/Cargo.toml` and `Cargo.lock` on `main` to the next version, so that builds of `main` carry it.

The workflow and the environment keep their names: PyPI trusted publishing is tied to both.
