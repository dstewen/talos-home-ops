---
description: Public inventory guidance and private asset record boundaries
---

# Device Inventory

The current device inventory is maintained privately. Public documentation does
not list installed hardware, asset identifiers, rack positions or wiring.

Keep device identities, hardware history, locations and maintenance details in
private asset records. See [Naming Conventions](reference/naming-conventions.md)
for the naming pattern and [Fairy Site](../sites/fairy/) for related documentation.

## What is private

The following are kept in private inventory records and are not published here:

- Serial numbers and hardware revisions
- Rack positions and physical topology
- Switch port assignments and cabling diagrams
- IP address assignments (management and pod networks)
- MAC addresses

## What is public

The following describe patterns and are safe to publish:

- Host naming conventions and prefixes
- Cluster architecture and node counts (not exact models)
- Network design patterns (segmentation, routing approaches)
- Operational procedures and runbooks

## Maintenance

Record changes when equipment moves or is replaced. Use that inventory when
planning maintenance or recovery.
