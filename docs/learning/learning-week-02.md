# Week 2 (Nov 23): Azure Policy as Code

- **Shipped:**
  - New YAML for the lab dispatch
  - lab-region-enforcement policy
  - Lab nightly cleanup
  - NIST SP 800-53 Rev 5 in audit mode (G1). Did NOT do G2.
  - The lab split
  - The week 02 lifecycle modules
- **Broke (and how I found it):**
  - The PR check on Terraform fails at the `fmt` stage if the files aren't already formatted. So far the only fix is formatting them myself. I wonder if CI can fix the format so it passes every time.
  - I noticed that the vars for one of the YAMLs wouldn't work because of the tfvars.
- **Learned:**
  - Practiced namespace creation, switching context, and deploying as part of drill 6. `create ns` creates the namespace. `set-context --namespace` changes the default namespace for the current context (for example `w2` this week). `-n` picks a namespace for one command, like `k get pods -n rocketchat`.
  - Drill 7 took me a couple of tries for the Job and CronJob, but only because of typos. I don't really know the purpose of a Job vs. a CronJob and when I'd create them. I also need more real-world practice with ConfigMaps and Secrets: what they're for and how they tie into Deployments and Pods. I did every step fine, though.
  - Azure Policy was interesting for how it all binds together. I still need to get familiar with its uses, how to group policies, and how to do it in a more enterprise-like way.
- **Commands I looked up twice:** Still need to get a lot more familiar with Kubernetes. Just need reps for a few weeks.
- **Next week:** Private Link and Private DNS (Week 3).
- **Notes:** I want to squeeze in a Discord bot or something similar soon, or at least one thing each week that I can deploy at home to interact with my lab, interact with my learning, or just be cool and useful for my tech life. I want suggestions so we can use our imagination. My wife and I both like tech, but I'm not good about going out and finding new ways to improve my life. (Done in Week 3 overflow: `lab-pulse`, `lab-digest` and the WoW reminder.)
