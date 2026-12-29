# 0011: Where the lab-api version lives

- Status: accepted
- Date: 2026-12-29

## Context

Five workloads in four namespaces share one image. The version was typed in seven files, and a merge without a bump overwrote a published tag. I deploy by hand now and may use Flux from Week 10.

## Options

| Option | Good | Bad |
|---|---|---|
| A. A Kustomize component holds the tag | One line, works with `apply -k` and Flux | The version is not visible in each app's YAML |
| B. A `VERSION` file and `sed` in `apply.sh` | Easy to follow | The YAML in git is not valid on its own |
| C. A script edits every file, CI checks | Deploying does not change | Seven changed files per release |

## Decision

**My pick:**
A

**Because:**
Its easy to manage version parity between all my apps, and is easy to scale out with new apps because its 1 file that changes, and new apps just ahve to reference that component in kustomize.

**What I give up:**
I give up easy management of version visualization via an apps yaml, and managing version differences between apps means I have to do heavy code mods to the python script, atleast for the check lab api version.

**What would change my mind:**
Maybe having an easier way to manage version changes for all apps as they get deployed, and updating them as new versions come  out via deployment. however, 1 thing I have to keep in mind, is this is a lab environment, and not necessarily how I would always do it in a secure or managed production environment, as we would likely do updates to apps 1 at a time, with full testing, etc.

## Consequences

- A version is published once. A code change without a new version fails the PR.
- `apply.sh` needs `--release` to change the version.
- Version tags, not digests, so I trust that nobody overwrites a tag by hand.