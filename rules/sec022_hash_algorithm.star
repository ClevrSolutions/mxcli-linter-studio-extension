# SEC022: Hash algorithm should be BCrypt or SSHA256
#
# Port of the ACR rule "Hash Algorithm should be BCrypt or SSHA256".
#
# Project settings → Runtime → "Hash algorithm" decides how Mendix stores hashed
# values such as user passwords. MD5 is broken, and unsalted SHA256 is fast to
# brute-force and open to rainbow tables. BCrypt (slow by design) and SSHA256
# (salted) are the acceptable choices.
#
# Values (as stored by Mendix): BCrypt, SSHA256, SHA256, MD5.
#
# Not flagged:
#   - an empty value (the setting could not be read) — nothing is guessed

RULE_ID = "SEC022"
RULE_NAME = "HashAlgorithm"
DESCRIPTION = "Project hash algorithm should be BCrypt or SSHA256, not SHA256 or MD5"
CATEGORY = "security"
SEVERITY = "error"

ALLOWED = ("BCrypt", "SSHA256")

def check():
    settings = project_settings()
    if settings == None:
        return []

    algorithm = settings.hash_algorithm
    if not algorithm or algorithm in ALLOWED:
        return []

    return [violation(
        message = "Project hash algorithm is '{}'; use BCrypt or SSHA256".format(algorithm),
        location = location(
            module = "",
            document_type = "project",
            document_name = "Project Settings",
        ),
        suggestion = "Set Project settings > Runtime > Hash algorithm to BCrypt or SSHA256",
    )]
