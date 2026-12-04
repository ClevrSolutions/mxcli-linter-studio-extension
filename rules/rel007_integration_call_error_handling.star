# REL007: Integration calls should have custom error handling
#
# Port (extended) of the ACR rule "REST/Web service should have custom error
# handling". Extended to Send REST request (Consumed REST service) and Call
# external action (consumed OData), which Mendix added after ACR was discontinued.
#
# Calls to external systems fail for reasons outside the app's control: network
# problems, timeouts, the remote system being down, 4xx/5xx responses. Failure is
# an expected outcome, not an exception. Details of the failure ($latestError and,
# for Call REST service, $latestHttpResponse with status code and body) are only
# available in a custom error handler on the calling activity itself.
#
# Covered actions (action_type):
#   RestCallAction           Call REST service
#   RestOperationCallAction  Send REST request (Consumed REST service)
#   WebServiceCallAction     Call web service
#   CallExternalAction       Call external action (consumed OData service)
#
# Error handling (error_handling_type):
#   Compliant:    Custom, CustomWithoutRollBack
#   Noncompliant: Rollback (the default), Abort, Continue
#     Continue is flagged too: it follows the normal flow as if the call succeeded,
#     so a failed call silently looks like a successful one.
#
# Not flagged:
#   - flows in the System module
#   - flows excluded from the project
#   - an empty error_handling_type (not stored / unknown) — nothing is guessed

RULE_ID = "REL007"
RULE_NAME = "IntegrationCallErrorHandling"
DESCRIPTION = "REST, web service and external (OData) action calls should have custom error handling"
CATEGORY = "reliability"
SEVERITY = "warning"

SKIP_MODULES = ("System",)

ACTION_LABELS = {
    "RestCallAction": "Call REST service",
    "RestOperationCallAction": "Send REST request",
    "WebServiceCallAction": "Call web service",
    "CallExternalAction": "Call external action",
}

COMPLIANT = ("Custom", "CustomWithoutRollBack")

HANDLING_LABELS = {
    "Rollback": "Rollback (default)",
    "Abort": "Abort",
    "Continue": "Continue",
}

DOC_TYPES = {
    "MICROFLOW": "Microflow",
    "NANOFLOW": "Nanoflow",
    "RULE": "Rule",
}

def check():
    violations = []

    for mf in microflows():
        if mf.excluded or mf.module_name in SKIP_MODULES:
            continue
        doc_type = DOC_TYPES.get(mf.microflow_type, "Microflow")

        for a in activities_for(mf.qualified_name, nested = True):
            label = ACTION_LABELS.get(a.action_type)
            if label == None:
                continue
            handling = a.error_handling_type
            if not handling or handling in COMPLIANT:
                continue

            target = a.action_ref or a.service_ref
            what = "'{}'".format(a.caption) if a.caption and not a.auto_generate_caption else label
            if target:
                what = "{} ({})".format(what, target)

            violations.append(violation(
                message = "{} in {} '{}' has error handling '{}' instead of custom error handling".format(
                    what, doc_type.lower(), mf.qualified_name, HANDLING_LABELS.get(handling, handling),
                ),
                location = location(
                    module = mf.module_name,
                    document_type = doc_type,
                    document_name = mf.qualified_name,
                    document_id = mf.id,
                ),
                suggestion = "Set the activity's error handling to 'Custom with rollback' or 'Custom without rollback' and handle the failure ($latestError{}) on the error path".format(
                    ", $latestHttpResponse" if a.action_type == "RestCallAction" else "",
                ),
            ))

    return violations
