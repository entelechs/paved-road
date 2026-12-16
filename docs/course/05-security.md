# 5. Security layers

**Tag:** v0.2.0 · **Files:** the whole road; summary in the README under *Safety controls*

The road is layered so that no single mistake, person, compromised dependency or pull request can put something
unsafe live. If one layer misses something, the next one is there.

```mermaid
flowchart TB
  L1[Laptop<br/>Claude Code rules, sandbox] --> L2[Pull request<br/>scans, tests, AI review, code owners]
  L2 --> L3[Pipeline itself<br/>pinned actions, no credentials near PR code]
  L3 --> L4[Release<br/>approvers, four eyes, deploy by digest]
  L4 --> L5[Production<br/>blue/green, automatic rollback, health checks]
  L5 --> L6[Afterwards<br/>monitoring, weekly scans, audit tags]
```

## Five ideas worth remembering

1. **No stored cloud passwords.** GitHub proves who it is to the cloud with OIDC for each run. Azure (or Google) trusts
   only a named GitHub environment of one repository. A leaked GitHub secret cannot be used from a laptop.
2. **Separate identities for preview and production.** The preview identity cannot touch production at all.
3. **Pin by hash.** A tag like `@v4` can be moved by whoever controls that action. A commit hash cannot. A check fails
   on any unpinned action.
4. **Deploy what you scanned.** The release deploys the image by its digest (`sha256:...`), so the image that was
   scanned is byte for byte the image that runs.
5. **Four eyes everywhere it matters.** The author never counts as a reviewer, and never as the releaser.

## What the pipeline does not do

A pipeline cannot replace a third-party pentest before a serious launch, backups with a restore drill, or a written
incident procedure. Lessons 8 and 9 add the last two; the pentest stays a person's job.

## Exercises

1. In the Azure portal (or Google console), open the federated credential of the release identity. What exactly does
   it trust?
2. Change one `uses:` line in a workflow from a hash to `@v4` on a branch. Which check fails?
3. List three people in your organisation and say which of them may: approve a pull request, approve a change under
   `/.github/`, press Release.
