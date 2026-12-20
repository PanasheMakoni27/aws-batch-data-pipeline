import os

import boto3

sns = boto3.client("sns")


def handler(event, context):
    """Turn a Glue job state-change event into a readable email."""
    detail = event.get("detail", {})
    job = detail.get("jobName", "unknown")
    state = detail.get("state", "unknown")
    run_id = detail.get("jobRunId", "unknown")
    reason = detail.get("message", "no message given")
    body = (
        f"Job: {job}\n"
        f"State: {state}\n"
        f"Run id: {run_id}\n"
        f"Time: {event.get('time', 'unknown')}\n"
        f"Reason: {reason}\n"
    )
    sns.publish(
        TopicArn=os.environ["TOPIC_ARN"],
        Subject=f"Glue job {state}: {job}"[:100],
        Message=body,
    )
    return {"sent": True}
