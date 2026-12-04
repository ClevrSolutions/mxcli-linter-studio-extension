# REL005: Delete behaviour "only if not associated" should have an error message
#
# Port of the ACR rule "Delete behaviour should have an error message if blue".
#
# When an association end is set to "Delete {entity} object only if it is not
# associated with {other entity} object(s)" (DeleteMeIfNoReferences), Studio Pro
# shows an error-message field. That message is what the end user sees when the
# delete is refused. Studio Pro allows it to be empty, which leaves the user with
# a generic or no explanation of why the object could not be deleted.
#
# Each association has two ends, each with its own delete behaviour and message:
#   - to_delete_behavior   / to_delete_error_message   (Mendix: Child*)
#   - from_delete_behavior / from_delete_error_message (Mendix: Parent*)
# Both are checked; each end is a separate finding.
#
# MULTI-LANGUAGE: the message is a translatable text, but associations() carries
# only ONE translation of it (en_US if present, else the alphabetically first
# language). So the rule also checks every project language:
#   - strings() has one row per non-empty translation, with context
#     "...DeleteBehavior.ChildErrorMessage" / "...ParentErrorMessage" and the
#     DeleteBehavior element's id as element_id.
#   - That element id cannot be joined to an association by name, so the row
#     group is found by matching the translation associations() did return.
#   - Languages from languages() with no row in that group are reported missing.
# If the same message text is used by several associations in a module, a
# language is only reported missing when it is missing for ALL of them (no false
# positives; a genuinely missing translation may then go unreported).
#
# Not flagged:
#   - associations in the System module (developers cannot change them)
#   - ends with any other delete behaviour (the message field is not shown)

RULE_ID = "REL005"
RULE_NAME = "DeleteBehaviorErrorMessage"
DESCRIPTION = "Delete behaviour 'only if not associated' should have an error message for the end user, in every project language"
CATEGORY = "reliability"
SEVERITY = "warning"

SKIP_MODULES = ("System",)

RESTRICTED = "DeleteMeIfNoReferences"

# Mendix property names of the message on each end.
TO_PROP = "ChildErrorMessage"
FROM_PROP = "ParentErrorMessage"

def check():
    violations = []

    project_langs = sorted([l.code for l in languages()])
    index = _message_index() if project_langs else {}

    for a in associations():
        if a.module_name in SKIP_MODULES:
            continue

        ends = [
            (a.to_delete_behavior, a.to_delete_error_message, TO_PROP, a.to_entity, a.from_entity),
            (a.from_delete_behavior, a.from_delete_error_message, FROM_PROP, a.from_entity, a.to_entity),
        ]
        for behavior, message, prop, deleted, other in ends:
            if behavior != RESTRICTED:
                continue

            if not message or not message.strip():
                problem = "no error message is set"
            else:
                missing = _missing_languages(index, a.module_name, prop, message, project_langs)
                if not missing:
                    continue
                problem = "the error message is missing for language(s): {}".format(", ".join(missing))

            violations.append(violation(
                message = "Association '{}': deleting a '{}' object is refused while it is associated with '{}', but {}".format(
                    a.qualified_name, deleted, other, problem,
                ),
                location = location(
                    module = a.module_name,
                    document_type = "Association",
                    document_name = a.qualified_name,
                ),
                suggestion = "Open the association's delete behaviour in Studio Pro and enter an error message (in every project language) that explains why the '{}' object cannot be deleted".format(deleted),
            ))

    return violations

# ---------------------------------------------------------------------------
# Translation helpers
# ---------------------------------------------------------------------------

def _message_index():
    """(module, prop) -> {element_id -> {"langs": {lang: True}, "texts": {text: True}}}
    built from strings() rows of delete-behaviour error messages."""
    index = {}
    for s in strings():
        ctx = s.context
        if "DeleteBehavior" not in ctx:
            continue
        if ctx.endswith(TO_PROP):
            prop = TO_PROP
        elif ctx.endswith(FROM_PROP):
            prop = FROM_PROP
        else:
            continue

        key = (s.module_name, prop)
        groups = index.get(key)
        if groups == None:
            groups = {}
            index[key] = groups
        g = groups.get(s.element_id)
        if g == None:
            g = {"langs": {}, "texts": {}}
            groups[s.element_id] = g
        g["langs"][s.language] = True
        g["texts"][s.value] = True
    return index

def _missing_languages(index, module, prop, message, project_langs):
    """Project languages missing for this end's message. A language counts as
    missing only if every delete-behaviour element in the module whose
    translations include `message` lacks it."""
    groups = index.get((module, prop), {})
    candidates = [g for g in groups.values() if message in g["texts"]]
    if not candidates:
        return []  # can't tie the message to strings() rows — don't guess

    missing = []
    for lang in project_langs:
        if all([lang not in g["langs"] for g in candidates]):
            missing.append(lang)
    return missing
