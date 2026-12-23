Paste each block under the matching heading in docs/learning/learning-week-05.md. Change the wording to yours.

## Shipped
- Ops console: a phone page that shows the three nodes and restarts Homepage, Kuma and the sandbox app (lab-api 0.1.5).

## Broke (and how I found it)
- The PR failed with "Repository access blocked" before any of my code ran. The cause was a typo in the action name (`actiions/checkout`), so GitHub looked for a different account.
- The Homepage status check for the ops app could not work, because the NetworkPolicy blocks every pod outside the `tailscale` namespace. I removed the check and kept the link.

## Learned
- A Role only works inside its own namespace, so each namespace needs its own Role and RoleBinding. The `subjects` line says who gets access, the `namespace` says where.
- Permission to patch a Deployment is more than "restart". It can also change the image or mount any Secret in that namespace.
- An identity header is only as trustworthy as the network path to the app. Without the NetworkPolicy, any pod could pretend to be me.

## Kubernetes this week
- RollingUpdate starts the new pod before stopping the old one (Homepage). Recreate stops the old one first (Kuma), because its volume allows one writer.
