# 0004: AKS network design

- Status: accepted
- Date: 2026-12-08

## Context

Week 4 adds a private AKS cluster, built in terraform/envs/lab-ephemeral and destroyed nightly (ADR 0002). The network it lands in already exists in lab-core:

- Hub vnet-hub (10.60.0.0/16) and spoke vnet-spoke1 (10.61.0.0/16), peered with forwarded traffic allowed in both directions.
- snet-spoke1-app (10.61.1.0/24) has route table rt-spoke1, which sends 0.0.0.0/0 to a hub NVA at 10.60.1.4, and NSG nsg-spoke1-app.
- snet-spoke1-pe (10.61.2.0/24) holds private endpoints.
- The Pi lab uses 10.50.0.0/24.

On 2026-12-08 I built the NVA (vm-hub-nva, a Linux VM in lab-ephemeral) and used it to learn how the spoke path behaves. Findings that shape this decision:

- A UDR next hop of VirtualAppliance only says where Azure sends a packet. It does not mean anything forwards it. The NVA needs IP forwarding enabled on its NIC, net.ipv4.ip_forward in Linux, and a NAT rule.
- Without NIC forwarding, packets leave the spoke and reach the NVA, get NAT'd, and the replies are dropped by Azure. A capture on the NVA looked perfect while the spoke never got a reply.
- NSGs are evaluated at the VM NIC against the original destination, independently of the UDR next hop. Routing and filtering are separate layers.
- The peering routes (10.60.0.0/16 and 10.61.0.0/16) are more specific than 0.0.0.0/0, so a UDR to None or to a broken NVA kills internet traffic but not traffic between hub and spoke.

At work, all north-south and east-west traffic goes through a Palo Alto firewall. The lab does not need to match it exactly, but similar patterns should be practiced where they make sense. Azure Firewall is out of scope (it bills by the hour and the budget is $150 a month).

## Options

| Option | What it is | Pros | Cons |
|---|---|---|---|
| A | AKS nodes in their own subnet with no route table, outbound type loadBalancer | Simple. Egress needs nothing but the cluster. Fewest ways to fail. | Egress bypasses the hub NVA and is not inspected. A public egress IP is created per cluster. |
| B | AKS nodes in their own subnet with a route table sending 0.0.0.0/0 to the NVA, outbound type userDefinedRouting | Mirrors the work pattern (all egress through the firewall). Egress is visible and testable in a capture. | The NVA must exist before the cluster is created. The NVA is a single B1s VM and a bottleneck and single point of failure. A missing NVA rule or NIC flag breaks node provisioning. |
| C | Azure Firewall in the hub, route table to it | Production-grade egress control with FQDN rules. | Bills by the hour even when idle. Not affordable at this budget. |

A second decision is how the private API server is exposed:

| Option | What it is | Pros | Cons |
|---|---|---|---|
| Classic private cluster | API server reached through a private endpoint and a private DNS zone | Fewer moving parts. Matches the private DNS work from Week 3. | Older pattern. |
| API Server VNet Integration | API server projected into a delegated subnet (minimum /28, delegated to Microsoft.ContainerService/managedClusters) | Current recommended pattern. No private endpoint needed. | Needs an extra delegated subnet, extra identity permissions, and has SKU limitations. More to troubleshoot for no lab benefit this week. |

## Decision

Option A for the first build, with Option B kept as a documented test area. Classic private cluster for the API server.

- Segmentation: the cluster gets its own node subnet, snet-spoke1-aks (10.61.3.0/24), created in lab-core with its own NSG (nsg-spoke1-aks). The subnet is free, permanent, and survives the nightly destroy. Keeping AKS in its own subnet separates its traffic from the app subnet, makes captures and NSG logs easier to read, and means a break in one subnet's route table or NSG does not affect the other.
- The node subnet is not delegated. Delegation to Microsoft.ContainerService/managedClusters is only needed for the API Server VNet Integration subnet and for Azure CNI pod subnets, neither of which we use. Any delegated subnet must stay separate from snet-spoke1-pe, because a delegated subnet cannot hold private endpoints.
- Network plugin: Azure CNI Overlay. Only nodes take addresses from the subnet. Pod CIDR 10.244.0.0/16. Service CIDR 10.245.0.0/16, DNS service IP 10.245.0.10. None of these overlap the hub, the spoke, or 10.50.0.0/24.
- API server: private cluster. The private DNS zone privatelink.eastus.azmk8s.io lives in lab-core (permanent) and is linked to the hub and spoke vnets, so the spoke and hub resolve the API to a private IP. The cluster's user-assigned identity gets Network Contributor on the AKS subnet and the roles needed on the zone. Verify the exact role set during the Wednesday build.
- Egress: standard load balancer outbound (Option A). The outbound type is a Terraform variable defaulting to loadBalancer, so Option B is a variable change plus a route table.
- Option B test area: a separate route table, rt-spoke1-aks (0.0.0.0/0 to 10.60.1.4), attached to snet-spoke1-aks before the cluster is created, with outbound type userDefinedRouting. It is separate from rt-spoke1 so one can be broken without the other. It is done as Week 5 overflow, and the NVA must be applied before the cluster.
- Azure Firewall (Option C) is not used. Revisit after a price check.
- The system node pool and any future user node pools share snet-spoke1-aks for now. Split them into separate subnets only when there is more than one pool and a reason to.

## Consequences

- The cluster API is reachable only from vnets linked to the private DNS zone. The Pi lab can reach it only after the Week 9 site-to-site VPN and hybrid DNS.
- Egress in Option A is not inspected. This is accepted for an ephemeral lab and must not be copied to a production design.
- Any NSG on snet-spoke1-aks must allow traffic within the node subnet range, since AKS does not manage the NSG on a subnet you bring yourself.
- The subnet, NSG, and DNS zone live in lab-core and persist, so the nightly destroy removes only the cluster. Cost is node hours only (control plane on the free tier), kept to one or two small nodes.
- Option B adds an ordering dependency: the NVA in lab-ephemeral must exist and have working NAT before the cluster is created, or node provisioning fails. It also adds a bandwidth limit, since every image pull goes through the B1s NVA.
- East-west inspection (AKS to the app subnet through the NVA) is not part of this decision. It would need more specific routes through the NVA and is a later exercise.
- Revisit when the Week 9 hybrid DNS lands, because the private zone must resolve from the Pi side.