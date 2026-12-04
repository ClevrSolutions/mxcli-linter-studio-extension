# REL004: Identical expressions should not be used on both sides of a binary operator
#
# Port of the ACR rule "Identical expressions should not be used on both sides of
# a binary operator".
#
# Using the same expression on both sides of an operator is almost always a
# copy-paste mistake: the result is fixed (`$a = $a` is always true, `$a != $a`
# always false, `$a - $a` always 0) or redundant (`$a and $a`).
#
# Noncompliant: $Order = $Order
# Noncompliant: $Order/Amount = $Order/Amount
# Noncompliant: @Module.Constant = @Module.Constant
# Noncompliant: $a > 5 and $b and $a > 5          (duplicate operand in an and/or chain)
# Compliant:    $Order/Amount = $Other/Amount
# Compliant:    $a + $a                          (+ and * are excluded: $a + $a is a valid 2 * $a)
#
# Scope:
#   - decision (exclusive split) conditions in microflows, nanoflows and rules
#   - XPath constraints (retrieves, access rules, widget data sources)
# mxcli does not expose other microflow expressions (change-object values,
# variable assignments, ...), so identical operands there are not detected.
#
# The comparison is structural: parentheses are ignored, but `$a + 1 = 1 + $a`
# is not recognised as identical. Expressions that fail to parse are skipped.

RULE_ID = "REL004"
RULE_NAME = "IdenticalOperands"
DESCRIPTION = "Identical expressions on both sides of a binary operator; the result is fixed or redundant"
CATEGORY = "reliability"
SEVERITY = "warning"

# Operators as produced by mxcli's expression parser (compared case-insensitively).
CHAIN_OPS = ["and", "or"]
PAIR_OPS = ["=", "!=", "<", "<=", ">", ">=", "-", "div", ":", "mod"]

DOC_TYPES = {
    "MICROFLOW": "Microflow",
    "NANOFLOW": "Nanoflow",
    "RULE": "Rule",
}

MAX_NODES = 2048

def check():
    violations = []

    # 1. Decision conditions
    for mf in microflows():
        if mf.excluded:
            continue
        doc_type = DOC_TYPES.get(mf.microflow_type, "Microflow")

        for a in activities_for(mf.qualified_name, nested = True):
            if a.activity_type != "ExclusiveSplit":
                continue
            cond = a.condition_expression
            if not cond or not cond.strip():
                continue  # rule-based split

            op = _find_identical(parse_xpath(cond))
            if op == None:
                continue

            label = a.caption if a.caption else "decision"
            violations.append(violation(
                message = "Decision '{}' in {} '{}' uses identical expressions on both sides of '{}': {}".format(
                    label, doc_type.lower(), mf.qualified_name, op, cond.strip(),
                ),
                location = location(
                    module = mf.module_name,
                    document_type = doc_type,
                    document_name = mf.qualified_name,
                    document_id = mf.id,
                ),
                suggestion = "One side was probably meant to be a different variable or attribute; fix it or simplify the condition",
            ))

    # 2. XPath constraints
    for e in xpath_expressions():
        if not e.xpath_expression:
            continue

        op = _find_identical(parse_xpath(e.xpath_expression))
        if op == None:
            continue

        violations.append(violation(
            message = "XPath in {} '{}' uses identical expressions on both sides of '{}': {}".format(
                e.document_type.lower(), e.document_qualified_name, op, e.xpath_expression.strip(),
            ),
            location = location(
                module = e.module_name,
                document_type = e.document_type.lower(),
                document_name = e.document_qualified_name,
                document_id = e.document_id,
            ),
            suggestion = "One side was probably meant to be a different attribute or value; fix it or remove the constraint",
        ))

    return violations

# ---------------------------------------------------------------------------
# AST helpers (all iterative — Starlark does not allow recursion)
# ---------------------------------------------------------------------------

def _find_identical(root):
    """Return the operator (lower-case) of the first binary operation whose
    operands are structurally identical, or None."""
    if root == None or root.kind == "recovered":
        return None
    stack = [root]
    for _ in range(MAX_NODES):
        if not stack:
            break
        node = stack.pop()
        if node == None:
            continue
        k = node.kind

        if k == "bin":
            op = node.op.lower()
            if op in CHAIN_OPS:
                # Flatten `a and b and a` so duplicates anywhere in the chain are found.
                seen = {}
                for operand in _flatten(node, op):
                    c = _canon(operand)
                    if c == None:
                        continue
                    if c in seen:
                        return op
                    seen[c] = True
            elif op in PAIR_OPS:
                left = _canon(node.left)
                if left != None and left == _canon(node.right):
                    return op
            stack.append(node.left)
            stack.append(node.right)
        elif k == "unary":
            stack.append(node.operand)
        elif k == "paren":
            stack.append(node.inner)
        elif k == "call":
            for arg in node.args:
                stack.append(arg)
        elif k == "if":
            stack.append(node.cond)
            stack.append(node.then)
            stack.append(node.else_)
        elif k == "attr_path":
            for p in node.predicates:
                stack.append(p)

    return None

def _unparen(node):
    for _ in range(64):
        if node != None and node.kind == "paren":
            node = node.inner
        else:
            break
    return node

def _flatten(node, op):
    """Operands of a chain of the same and/or operator, parentheses ignored."""
    operands = []
    stack = [node]
    for _ in range(MAX_NODES):
        if not stack:
            break
        n = _unparen(stack.pop())
        if n != None and n.kind == "bin" and n.op.lower() == op:
            stack.append(n.right)
            stack.append(n.left)
        else:
            operands.append(n)
    return operands

def _canon(root):
    """Canonical string for an expression tree (pre-order, parentheses dropped),
    or None if it contains anything that cannot be compared reliably."""
    out = []
    stack = [root]
    for _ in range(MAX_NODES):
        if not stack:
            break
        n = stack.pop()
        if n == None:
            out.append("nil")
            continue
        k = n.kind

        if k == "paren":
            stack.append(n.inner)
        elif k == "bin":
            out.append("bin:" + n.op.lower())
            stack.append(n.right)
            stack.append(n.left)
        elif k == "unary":
            out.append("unary:" + n.op.lower())
            stack.append(n.operand)
        elif k == "call":
            out.append("call:{}/{}".format(n.name.lower(), len(n.args)))
            for arg in reversed(n.args):
                stack.append(arg)
        elif k == "if":
            out.append("if")
            stack.append(n.else_)
            stack.append(n.then)
            stack.append(n.cond)
        elif k == "attr_path":
            preds = n.predicates
            out.append("attr:{}:{}/{}".format(n.variable, "/".join(n.path), len(preds)))
            for p in reversed(preds):
                stack.append(p)
        elif k == "string":
            out.append("str:" + repr(n.value))
        elif k == "number":
            out.append("num:" + str(n.value))
        elif k == "bool":
            out.append("bool:" + str(n.value))
        elif k == "variable":
            out.append("var:" + n.name)
        elif k == "qname":
            out.append("qname:{}.{}.{}".format(n.module, n.name, n.sub))
        elif k == "constant":
            out.append("const:" + str(n.qname))
        elif k == "token":
            out.append("token:{}:{}".format(n.token, str(n.arg)))
        elif k in ("empty", "null"):
            out.append(k)
        else:
            return None  # recovered / unknown — don't compare

    if stack:
        return None  # budget exhausted
    return "|".join(out)
