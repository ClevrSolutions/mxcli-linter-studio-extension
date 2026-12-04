# REL006: Entity events should have either no or exactly one handler
#
# Port of the ACR rule "Entity events should have either no or exactly one handler".
#
# An entity may register several event handlers for the same moment + event
# (e.g. two "before commit" handlers). Mendix gives the developer no control over
# the order in which those handlers run, so behaviour that depends on one handler
# running before the other is unpredictable. Combine them into one handler
# microflow that calls the logic in an explicit order.
#
# Noncompliant: Sales.Order has two Before Commit handlers
# Compliant:    Sales.Order has one Before Commit and one After Commit handler
#
# One finding per (entity, moment, event) combination with more than one handler.
# Only handlers registered on the entity itself are counted; handlers inherited
# from a generalization are not.
#
# Not flagged:
#   - entities in the System module (developers cannot add event handlers there)

RULE_ID = "REL006"
RULE_NAME = "SingleEventHandler"
DESCRIPTION = "Each entity should have at most one event handler per moment and event (e.g. one Before Commit)"
CATEGORY = "reliability"
SEVERITY = "warning"

SKIP_MODULES = ("System",)

def check():
    violations = []

    # (entity, moment, event) -> [handler microflows], in catalog order
    groups = {}
    modules = {}
    for h in entity_event_handlers():
        if h.module_name in SKIP_MODULES:
            continue
        key = (h.entity, h.moment, h.event)
        if key not in groups:
            groups[key] = []
            modules[key] = h.module_name
        groups[key].append(h.microflow if h.microflow else "(no microflow)")

    for key in sorted(groups.keys()):
        handlers = groups[key]
        if len(handlers) < 2:
            continue
        entity, moment, event = key
        combo = "{} {}".format(moment.lower(), _event_label(event))

        violations.append(violation(
            message = "Entity '{}' has {} {} event handlers ({}); their execution order cannot be controlled".format(
                entity, len(handlers), combo, ", ".join(handlers),
            ),
            location = location(
                module = modules[key],
                document_type = "Entity",
                document_name = entity,
            ),
            suggestion = "Replace the {} handlers with a single {} handler microflow that calls the logic in the required order".format(
                combo, combo,
            ),
        ))

    return violations

def _event_label(event):
    # Mendix stores "RollBack"; show it as a normal word.
    return event.lower()
