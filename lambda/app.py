import json
import boto3
import uuid
import os
from datetime import datetime
from boto3.dynamodb.conditions import Key

dynamodb = boto3.resource("dynamodb")
table = dynamodb.Table(os.environ["TABLE_NAME"])

def lambda_handler(event, context):
    try:
        claims = event["requestContext"]["authorizer"]["jwt"]["claims"]
        user_id = claims["sub"]
        groups = claims.get("cognito:groups", [])

        http_method = event["requestContext"]["http"]["method"]
        body = json.loads(event.get("body", "{}")) if event.get("body") else {}

        # -------------------------------
        # Admin RBAC — Full Access
        # -------------------------------
        if "admin" in groups:
            if http_method == "POST":
                return create_task(user_id, body)
            elif http_method == "GET":
                return list_all_tasks()
            elif http_method == "DELETE":
                return delete_task(body.get("task_id"))
            else:
                return error("Unsupported operation")

        # -------------------------------
        # Editor RBAC — CRUD on Own Tasks
        # -------------------------------
        elif "editor" in groups:
            if http_method == "POST":
                return create_task(user_id, body)
            elif http_method == "GET":
                return list_user_tasks(user_id)
            elif http_method == "PATCH":
                return update_task(user_id, body)
            else:
                return error("Not authorized")

        # -------------------------------
        # Viewer RBAC — Read Only
        # -------------------------------
        elif "viewer" in groups:
            if http_method == "GET":
                return list_user_tasks(user_id)
            else:
                return error("Viewers cannot modify data")

        else:
            return error("User group not assigned")

    except Exception as e:
        return {"statusCode": 500, "body": json.dumps({"error": str(e)})}


# -------------------------------
# CRUD Operations
# -------------------------------
def create_task(user_id, body):
    item = {
        "user_id": user_id,
        "task_id": str(uuid.uuid4()),
        "title": body["title"],
        "description": body.get("description", ""),
        "status": "pending",
        "created_at": datetime.utcnow().isoformat()
    }
    table.put_item(Item=item)
    return {"statusCode": 201, "body": json.dumps(item)}

def list_user_tasks(user_id):
    response = table.query(KeyConditionExpression=Key("user_id").eq(user_id))
    return {"statusCode": 200, "body": json.dumps(response["Items"])}

def list_all_tasks():
    scan = table.scan()
    return {"statusCode": 200, "body": json.dumps(scan["Items"])}

def update_task(user_id, body):
    task_id = body.get("task_id")
    if not task_id:
        return error("Missing task_id")

    table.update_item(
        Key={"user_id": user_id, "task_id": task_id},
        UpdateExpression="SET #s = :status",
        ExpressionAttributeNames={"#s": "status"},
        ExpressionAttributeValues={":status": body.get("status", "pending")}
    )
    return {"statusCode": 200, "body": json.dumps({"message": "Task updated"})}

def delete_task(task_id):
    if not task_id:
        return error("Missing task_id")

    # Admin deletes by scanning all users
    table.delete_item(Key={"user_id": "admin", "task_id": task_id})
    return {"statusCode": 200, "body": json.dumps({"message": "Task deleted"})}

def error(msg):
    return {"statusCode": 403, "body": json.dumps({"error": msg})}
