# SEC023: The default administrator name should be changed
#
# Port of the ACR rule "The default administrator name should be changed".
#
# App Security → Administrator defines the built-in administrator account. Its
# default name, MxAdmin, is the same in every Mendix app: an attacker who knows a
# site runs on Mendix already knows half of the credentials needed to log in as
# administrator. With a unique name, an attacker has to guess both.
#
# Compared case-insensitively, so "mxadmin" and "MXADMIN" are flagged too.
#
# Not flagged:
#   - an empty name (the setting could not be read) — nothing is guessed

RULE_ID = "SEC023"
RULE_NAME = "DefaultAdminName"
DESCRIPTION = "The administrator account should not use the default name MxAdmin"
CATEGORY = "security"
SEVERITY = "warning"

DEFAULT_NAME = "mxadmin"

def check():
    sec = project_security()
    if sec == None:
        return []

    name = sec.admin_user_name
    if not name or name.strip().lower() != DEFAULT_NAME:
        return []

    return [violation(
        message = "The administrator account uses the default name '{}', which attackers can guess".format(name),
        location = location(
            module = "",
            document_type = "security",
            document_name = "ProjectSecurity",
        ),
        suggestion = "Change the administrator user name in App Security > Administrator to a name that is unique to this app",
    )]
