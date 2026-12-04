# SEC021: Access rule XPath constraints should only use members the roles cannot write
#
# Port of the ACR rule "Entity access rules should be using attributes/associations
# with at most read access in XPath constraints".
#
# An access rule's XPath constraint decides WHICH objects its module roles may
# access. If those same roles can write an attribute or association the constraint
# depends on, a user can change that member and thereby move objects into (or out
# of) their own access scope — the constraint no longer protects anything.
#
# Noncompliant: rule [Sales.Order_Account = '[%CurrentUser%]'] for Sales.User,
#               while Sales.User can write association Sales.Order_Account
# Noncompliant: rule [Sales.Order_Customer/Sales.Customer/Region = 'EU'] for
#               Sales.User, while Sales.User can write Sales.Customer.Region
# Compliant:    the same rules where Sales.User only has read access to those members
#
# What is checked (every member along every path, including inside predicates):
#   - attribute steps: write access to that attribute on the entity the path is at
#   - association steps: write access to that association on either end entity
#     (Mendix lists association rights on the owning side, or both for owner Both)
# Whose write access counts — evaluated per USER ROLE, because that is what a user
# actually has: every user role that includes at least one of the access rule's
# module roles. For such a user role, a member is a problem when ANY of its module
# roles (from any module) can write it, through any access rule on the entity that
# holds the member. Module roles not assigned to any user role cannot affect a real
# user and produce no findings.
#
# Conservative choices (they can only cause a missed finding, never a wrong one):
#   - access rules inherited from a generalization are not taken into account
#   - a path step that cannot be resolved to an entity/association stops that path
#   - XPath constraints that fail to parse are skipped
#
# Not flagged:
#   - entities in the System module (developers cannot change their access rules)
#   - access rules without an XPath constraint

RULE_ID = "SEC021"
RULE_NAME = "XPathMembersWritable"
DESCRIPTION = "Access rule XPath constraints should only use attributes/associations the rule's roles can at most read"
CATEGORY = "security"
SEVERITY = "error"

SKIP_MODULES = ("System",)

MAX_NODES = 4096

def check():
    violations = []

    # --- Model lookups -----------------------------------------------------
    entity_names = {}
    for e in entities():
        entity_names[e.qualified_name] = True

    assoc_ends = {}  # qualified association name -> (from_entity, to_entity)
    for a in associations():
        assoc_ends[a.qualified_name] = (a.from_entity, a.to_entity)

    # --- Permissions -------------------------------------------------------
    # writable[(entity, member short name, module role)] = True
    writable = {}
    # rules[access_rule_id] = {"entity", "module", "index", "xpath", "roles"}
    rules = {}
    order = []
    for p in permissions():
        if p.element_type != "ENTITY":
            continue
        if p.access_type == "MEMBER_WRITE" and p.member_name:
            writable[(p.element_name, _short(p.member_name), p.module_role_name)] = True
        if not p.access_rule_id or not p.xpath_constraint:
            continue
        # p.module_name is the ROLE's module; the entity's module is what counts.
        entity_module = p.element_name.split(".")[0]
        if entity_module in SKIP_MODULES:
            continue
        r = rules.get(p.access_rule_id)
        if r == None:
            r = {
                "entity": p.element_name,
                "module": entity_module,
                "index": p.access_rule_index,
                "xpath": p.xpath_constraint,
                "roles": {},
            }
            rules[p.access_rule_id] = r
            order.append(p.access_rule_id)
        if p.module_role_name:
            r["roles"][p.module_role_name] = True

    # --- User roles ---------------------------------------------------------
    user_roles_list = []  # [(user role name, [module roles])]
    for u in user_roles():
        user_roles_list.append((u.name, list(u.module_roles)))

    # --- Check each constrained access rule --------------------------------
    for rule_id in order:
        r = rules[rule_id]
        ast = parse_xpath(r["xpath"])
        if ast == None or ast.kind == "recovered":
            continue

        # User roles this access rule applies to.
        applicable = []
        for name, mroles in user_roles_list:
            for mr in mroles:
                if mr in r["roles"]:
                    applicable.append((name, mroles))
                    break
        if not applicable:
            continue

        refs = _member_refs(ast, r["entity"], entity_names, assoc_ends)

        found = {}   # member label -> ["UserRole (via ModuleRole, ...)"]
        found_order = []
        for ref in refs:
            kind, holders, member, label = ref
            if label in found:
                continue
            hits = []
            for name, mroles in applicable:
                writers = []
                for mr in mroles:
                    for holder in holders:
                        if (holder, member, mr) in writable:
                            writers.append(mr)
                            break
                if writers:
                    hits.append("{} (via {})".format(name, ", ".join(writers)))
            if hits:
                found[label] = hits
                found_order.append(label)

        if not found_order:
            continue

        parts = ["{} is writable for user role {}".format(lbl, "; ".join(found[lbl])) for lbl in found_order]
        violations.append(violation(
            message = "Access rule #{} on entity '{}' constrains on members its users can write: {}. XPath: {}".format(
                r["index"] + 1, r["entity"], "; ".join(parts), r["xpath"].strip(),
            ),
            location = location(
                module = r["module"],
                document_type = "Entity",
                document_name = r["entity"],
            ),
            suggestion = "Make the members used in the XPath constraint read-only for every module role of the listed user roles, or constrain on members they cannot change",
        ))

    return violations

# ---------------------------------------------------------------------------
# XPath walking (iterative — Starlark does not allow recursion)
# ---------------------------------------------------------------------------

def _short(name):
    """Last dot-separated part: 'Sales.Order.Status' -> 'Status'."""
    parts = name.split(".")
    return parts[len(parts) - 1]

def _assoc_ref(assoc, assoc_ends):
    ends = assoc_ends[assoc]
    holders = [ends[0]]
    if ends[1] != ends[0]:
        holders.append(ends[1])
    return ("association", holders, _short(assoc), assoc)

def _attr_ref(entity, attr):
    return ("attribute", [entity], _short(attr), "{}.{}".format(entity, _short(attr)))

def _member_refs(root, start_entity, entity_names, assoc_ends):
    """Every attribute/association the XPath reads, as
    (kind, [entities holding the member's rights], member short name, label)."""
    refs = []
    stack = [(root, start_entity)]
    for _ in range(MAX_NODES):
        if not stack:
            break
        node, ctx = stack.pop()
        if node == None:
            continue
        k = node.kind

        if k == "variable":
            # In an access-rule XPath a bare identifier is an attribute of the
            # context entity (there are no $variables in access rules).
            if ctx != None:
                refs.append(_attr_ref(ctx, node.name))
        elif k == "qname":
            # Module.Name with no third part, standing alone: an association.
            qn = "{}.{}".format(node.module, node.name)
            if node.sub == "" and qn in assoc_ends:
                refs.append(_assoc_ref(qn, assoc_ends))
        elif k == "attr_path":
            if node.variable:
                continue  # $variable path — not part of an access rule
            cur = ctx
            steps = node.path
            preds = node.predicates
            for i in range(len(steps)):
                step = steps[i]
                if "." not in step:
                    # attribute (always the last real step)
                    if cur != None:
                        refs.append(_attr_ref(cur, step))
                elif step in assoc_ends:
                    refs.append(_assoc_ref(step, assoc_ends))
                    ends = assoc_ends[step]
                    nxt = None
                    if i + 1 < len(steps) and steps[i + 1] in entity_names:
                        nxt = steps[i + 1]          # explicit entity step follows
                    elif cur == ends[0] and cur != ends[1]:
                        nxt = ends[1]
                    elif cur == ends[1] and cur != ends[0]:
                        nxt = ends[0]
                    cur = nxt
                elif step in entity_names:
                    cur = step
                else:
                    cur = None  # unknown step — stop resolving this path
                if i < len(preds) and preds[i] != None and preds[i].kind != "null":
                    stack.append((preds[i], cur))
                if cur == None and "." in step and step not in entity_names and step not in assoc_ends:
                    break
        elif k == "bin":
            stack.append((node.left, ctx))
            stack.append((node.right, ctx))
        elif k == "unary":
            stack.append((node.operand, ctx))
        elif k == "paren":
            stack.append((node.inner, ctx))
        elif k == "call":
            for arg in node.args:
                stack.append((arg, ctx))
        elif k == "if":
            stack.append((node.cond, ctx))
            stack.append((node.then, ctx))
            stack.append((node.else_, ctx))

    return refs
