# REL003: Decision conditions should include at least one variable
#
# Port of the ACR rule "Conditions should always include at least one variable".
#
# A decision (exclusive split) whose condition references no $variable always
# evaluates to the same result, so one of its branches is dead code. This usually
# signals a leftover debugging shortcut (`true`, `1 = 1`) or a modelling mistake.
#
# Noncompliant: true
# Noncompliant: 1 = 1
# Noncompliant: 'a' = 'a'
# Compliant:    $Order/Amount > 10
# Compliant:    $currentUser != empty
#
# Not flagged:
#   - rule-based splits (condition_expression is empty; the rule gets the inputs)
#   - constants (@Module.Constant) — a common per-environment feature-flag pattern
#   - tokens ([%CurrentDateTime%] etc.) — they change at runtime
#   - conditions that fail to parse (kind "recovered") — no false positives on syntax
#     the expression parser does not understand
#   - flows excluded from the project

RULE_ID = "REL003"
RULE_NAME = "ConditionWithoutVariable"
DESCRIPTION = "Decision conditions should reference at least one variable; a constant condition makes a branch unreachable"
CATEGORY = "reliability"
SEVERITY = "warning"

# Microflow type → document_type used in locations.
DOC_TYPES = {
    "MICROFLOW": "Microflow",
    "NANOFLOW": "Nanoflow",
    "RULE": "Rule",
}

def check():
    violations = []

    for mf in microflows():
        if mf.excluded:
            continue

        for a in activities_for(mf.qualified_name, nested = True):
            if a.activity_type != "ExclusiveSplit":
                continue
            cond = a.condition_expression
            if not cond or not cond.strip():
                continue  # rule-based split

            ast = parse_xpath(cond)
            if ast == None or ast.kind == "recovered":
                continue
            if _is_dynamic(ast):
                continue

            label = a.caption if a.caption else "decision"
            violations.append(violation(
                message = "Decision '{}' in {} '{}' has a condition without any variable: {}".format(
                    label,
                    DOC_TYPES.get(mf.microflow_type, "Microflow").lower(),
                    mf.qualified_name,
                    cond.strip(),
                ),
                location = location(
                    module = mf.module_name,
                    document_type = DOC_TYPES.get(mf.microflow_type, "Microflow"),
                    document_name = mf.qualified_name,
                    document_id = mf.id,
                ),
                suggestion = "Base the condition on a variable or parameter, or remove the decision and keep only the branch that is always taken",
            ))

    return violations

# ---------------------------------------------------------------------------
# AST helpers
# ---------------------------------------------------------------------------

def _is_dynamic(root):
    """True if the expression references a $variable, an attribute path on a
    variable, a constant, or a token anywhere in its tree. Iterative walk —
    Starlark does not allow recursion."""
    stack = [root]
    for _ in range(512):
        if not stack:
            break
        node = stack.pop()
        if node == None:
            continue
        k = node.kind

        if k in ("variable", "constant", "token"):
            return True
        if k == "attr_path":
            if node.variable:
                return True
            for p in node.predicates:
                stack.append(p)
        elif k == "bin":
            stack.append(node.left)
            stack.append(node.right)
        elif k == "unary":
            stack.append(node.operand)
        elif k == "call":
            for arg in node.args:
                stack.append(arg)
        elif k == "paren":
            stack.append(node.inner)
        elif k == "if":
            stack.append(node.cond)
            stack.append(node.then)
            stack.append(node.else_)
        elif k == "unknown":
            # Unknown construct — don't risk a false positive.
            return True

    # Stack not exhausted within the budget → treat as dynamic (no false positive).
    return len(stack) > 0
