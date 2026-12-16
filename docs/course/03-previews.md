# 3. Previews

**Tag:** v0.2.0 · **Files:** `.github/workflows/preview.yml`, `.github/deploy/`

Every pull request gets its own copy of the app at its own address, behind sign-in, with test data. The link appears
as a comment on the pull request. When the pull request closes, the preview is deleted.

```mermaid
sequenceDiagram
  actor Dev as Developer
  participant GH as GitHub
  participant B as Build job (no credentials)
  participant D as Deploy job (preview identity)
  participant C as Cloud
  Dev->>GH: open or update pull request
  GH->>B: build the image from the PR's code
  B-->>GH: image as artifact
  GH->>D: deploy, using scripts from main
  D->>C: start <app>-pr-<n> behind sign-in
  D->>C: check: is it reachable WITHOUT sign-in? (must fail)
  D-->>GH: comment with the preview link
  Dev->>GH: close or merge
  GH->>D: clean up
  D->>C: delete the preview and its images
```

## Two safety rules you can see in the diagram

**The pull request's code never runs next to a credential.** The image is built in a job that has no cloud access.
The job that does have access deploys that image but runs scripts taken from `main`, not from the pull request. So a
pull request that edits `run.sh` to print the cloud token gets nothing: its edited script is never executed with the
token. (After merge it would be, which is why `/.github/` needs the reviewer.)

**A preview must not be public.** After deploying, the job tries to open the preview without signing in. If that
works, the check fails.

## Test data only

Previews never get production data or production keys. They use the `preview` environment in GitHub, with its own
identity that can only touch the preview resources.

## Exercises

1. Open a pull request and follow the link in the bot comment in a private window. What do you see before signing in?
2. Find the line in `preview.yml` that checks out `main` for the deploy scripts. Explain to a colleague why it is there.
3. Close the pull request. How long until the preview address stops answering?
