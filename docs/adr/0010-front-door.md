# 0010: How traffic gets into AKS

- Status: accepted
- Date: 12/31/2026

## Context

The private AKS cluster needs one public entry point with a web application firewall. The cluster is rebuilt often. The repo is public and the budget is $150 a month.

## Options

| Option | How it works | Good | Bad | TLDR |
|---|---|---|---|---|
| A | Application Gateway in Terraform, pointing at an internal load balancer with a fixed private IP | Only knows IP, not the cluster. Rebuilding AKS with same IP and it works again. Every listener, probe, and rule is visible in terraform if deployed that way | Each app means another TF change, so as things grow, this becomes more tedious to manage. While cluster is down, user gets 502 | Platform team controls everything |
| B | Application Gateway Ingress Controller: a pod in AKS rewrites the gateway from Ingress objects | its a managed service, app teams pushes an app with a normal ingress. No true change to terraform when new apps deploy | it takes over control of your application gateway, so you would still ahve to have an application gateway deployed as well and it rewrites. so if this capability deploys with aks, and I made changes to the current gateway, it could overwrite those settings every time | automation on older gateway |
| C | Application Gateway for Containers: a newer service, driven from Kubernetes through Gateway API | special built for AKS. app teams own their own rotues, platform team owns entry point. lowest WAF hourly cost | needs controller in cluster, and own delegated subnet. routes live in K8, so must be re-deployed with every rebuild. better for a production environment (I think) | app teams serve themselves |
| D | Azure Front Door: global entry at Microsoft's edge | global management of entry based on region, with failover, caching, and attacks filtered far from network. | private app needs premium plus the private link connection to cluster load balancer. load balancer dies with cluster, so will have to constantly recreate and approve the link after rebuild. | global reach |

**My pick:**
A

**Because:**
Allows for consistent deployment, and practice with an app gateway and setting one up. because this is a lab environment, it also gives me more exposure in adding and managing new apps as they come online. Since I work platform/infrastructure, its natural for it to fall to me to manage this. Also, it only knows an IP not the cluster, so deployment is consistent.
**What I give up:**
I largely give up automation of rules and management from B and C. I also give up global reach for apps by not using D. 
**What would change my mind:**
If my deployed apps became too unruly, or if I wanted to hand over some automation, I would choose C as that is the microsoft recommendation as well over B. C would mean more work inside of AKS however, and more requirements than other options. If I needed global reach, or had apps that would benefit from having caches for users in other regions, Front door would be the pic.  
## Consequences

-
