# Week 1 (Nov 16 2026): Azure foundation

- **Shipped:** Drills 1-5 (guided). State storage account `stlabtfstate19140`. Deployed the budget and the Terraform workflows for GitHub OIDC. Deployed the test lab and destroyed it.
- **Broke (and how I found it):**
  - pi-node2 dropped offline at 19:40 (SSD likely browned out). Found it with `k describe node pi-node2` showing `Kubelet stopped posting node status`. It was still down after the first restart; a second restart brought it back.
  - I keep having trouble with vi on the Pi nodes. Arrow keys in insert mode add characters. I switched to nano because it behaves more consistently.
  - Broke the GitHub workflow with a syntax error. I need to get better at understanding and building my own workflow files.
- **Learned:**
  - A Pending pod's answer is in the Events at the bottom of `describe`.
  - The hardest part is getting used to pulling YAML from the Kubernetes docs. A reference for where to look and what to copy would help.
  - I skipped the jsonpath part of drill 5 step 4. It feels tedious, so it needs more practice.
  - I need to work on the syntax for creating a namespace vs. using one.
  - The lab Terraform doesn't follow what I use at work, where I reference modules to build things. I may refactor later labs that way, but this is a lab environment, so TBD.
  - I used autocomplete a lot for the Terraform. It felt like cheating, but it's normal at this point. I need to embrace it a little, while still learning what each thing does.
- **Commands I looked up twice:**
  ```bash
  k get endpointslices -l kubernetes.io/service-name=web
  ```
  I had a hard time with the git and gh commands because I'm not used to them. I need a lot more practice. These two made little sense to me:
  ```powershell
  gh pr create --fill
  gh pr checks --watch
  ```
- **Next week:** Azure Policy as Code.

## Notes by topic (Week 1)

**SSH and access**

- `Permission denied (publickey)`: the Imager key box only had the middle of the key. A public key is the whole line: `ssh-ed25519 AAAA... azure-lab`. Fixed by pushing the `.pub` over SSH with temporary password auth.
- A key named `id_ed25519_lab` isn't tried by default; it needs `-i` or `IdentityFile` in `~/.ssh/config` (plus `IdentitiesOnly yes`).
- `ssh host 'sudo ...'` fails with "a terminal is required"; use `ssh -t`.
- Repeated passphrase prompts: start the `ssh-agent` service and `ssh-add` the key once.
- The `.ssh` folder doesn't exist on a new machine until created, and `config` must not end in `.txt`.
- Windows SSH rejects private keys with loose permissions; use `icacls` to lock them to my user.

**Pi hardware**

- pi-node2 dropped its SSD once (ping worked, SSH reset, kubelet stopped). `usb_max_current_enable` was already 1 on all nodes. Watch item: if it recurs, photograph the HDMI console before rebooting, check `vcgencmd get_throttled`, and swap the cable/port.

**K3s / kubectl**

- K3s's built-in kubectl reads the root-only `/etc/rancher/k3s/k3s.yaml` unless `KUBECONFIG` is set, and prints `config.yaml: permission denied` warnings. Fixed with upstream kubectl in `~/.local/bin` plus `export KUBECONFIG=$HOME/.kube/config`.
- `Get-PiKubeconfig.ps1` failed until step 16 (copying the kubeconfig to `~/.kube/config`) was done first.
- The smoke test pod was stuck Pending with a node down: topology spread counts a down node as empty. Fix: `nodeTaintsPolicy: Honor`.
- Pods on an unreachable node stay `Terminating` until it returns. Kubernetes doesn't rebalance; `k rollout restart` re-spreads.
- `memory: 128 Mi` is invalid; no space (`128Mi`). Lowercase `m` means milli.
- A pod pinned via `nodeSelector` to a down node stays Pending; check `k get nodes` before blaming the YAML.
- NetworkPolicy has no `create` command; copy it from the docs ("Default policies"). Use `:set paste` in vim.
- An allowed client got "connection refused": `run --rm` test pods fire before the policy controller registers them. Test from long-lived pods with `k exec`. On K3s, blocked traffic can show "refused", not just a timeout.

**Git / GitHub**

- `New-LabIssues.ps1` milestone creation failed (`gh api -f` in PowerShell). Rewrote it to send JSON on stdin and be re-runnable.
- Workflows never ran: the repo content sat in an `azure-lab/` subfolder, and GitHub only reads `.github/workflows` at the repo root. Fixed with `git mv` to the root.
- PR workflow: branch, commit, push, PR, checks, merge, back to `main`, pull. Push more commits to the same branch to update an open PR.
- VS Code "Unable to resolve action" warnings come from the extension, not GitHub. GitHub's checks are the source of truth.
- Downloaded zip files triggered security prompts; `Get-ChildItem -Recurse -File | Unblock-File`.

**Azure / Terraform / OIDC**

- `--query appID` returned nothing (JMESPath is case-sensitive: `appId`). Don't rerun `az ad app create`; app names aren't unique.
- PowerShell splits `-backend-config=backend.hcl` at the dot; quote it: `"-backend-config=backend.hcl"`.
- PowerShell strips `"` from args to native programs; pipe JSON into `gh variable set` instead.
- OIDC `AADSTS700213`: the federated credential subject must match exactly. GitHub now sends `repo:Owner@id/repo@id:...`, and the error message shows the real subject. The repo name was `homelab-wake1`, not `azure-lab`.
- The VM `admin_ssh_public_key` placeholder (`AAAA...`) fails to decode; it needs the real full public key line.
