terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# -------------------------------
# DynamoDB Table
# -------------------------------
resource "aws_dynamodb_table" "tasks" {
  name           = "tasks"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "user_id"
  range_key      = "task_id"

  attribute {
    name = "user_id"
    type = "S"
  }

  attribute {
    name = "task_id"
    type = "S"
  }

  tags = {
    Environment = var.env
  }
}

# -------------------------------
# Cognito User Pool + Client
# -------------------------------
resource "aws_cognito_user_pool" "task_users" {
  name = "taskapp-users"
  auto_verified_attributes = ["email"]
}

resource "aws_cognito_user_pool_client" "task_client" {
  name         = "taskapp-client"
  user_pool_id = aws_cognito_user_pool.task_users.id
  generate_secret = false
  allowed_oauth_flows = ["code"]
  allowed_oauth_scopes = ["email", "openid"]
  allowed_oauth_flows_user_pool_client = true
  callback_urls = ["http://localhost:3000"]
  logout_urls   = ["http://localhost:3000"]
  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
    "ALLOW_USER_SRP_AUTH"
  ]

}


# -------------------------------
# Cognito Groups (RBAC)
# -------------------------------
resource "aws_cognito_user_group" "admin" {
  name         = "admin"
  user_pool_id = aws_cognito_user_pool.task_users.id
  description  = "Admins can view, edit, and delete all tasks"
}

resource "aws_cognito_user_group" "editor" {
  name         = "editor"
  user_pool_id = aws_cognito_user_pool.task_users.id
  description  = "Editors can view and edit their own tasks"
}

resource "aws_cognito_user_group" "viewer" {
  name         = "viewer"
  user_pool_id = aws_cognito_user_pool.task_users.id
  description  = "Viewers can only list their own tasks"
}

# -------------------------------
# Demo Users (for testing RBAC)
# -------------------------------
resource "aws_cognito_user" "admin_user" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  username     = "admin@example.com"
  attributes = {
    email = "admin@example.com"
  }
  temporary_password = "Admin123!"
}

resource "aws_cognito_user" "editor_user" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  username     = "editor@example.com"
  attributes = {
    email = "editor@example.com"
  }
  temporary_password = "Editor123!"
}

resource "aws_cognito_user" "viewer_user" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  username     = "viewer@example.com"
  attributes = {
    email = "viewer@example.com"
  }
  temporary_password = "Viewer123!"
}

# Assign users to groups
resource "aws_cognito_user_in_group" "admin_mapping" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  group_name   = aws_cognito_user_group.admin.name
  username     = aws_cognito_user.admin_user.username
}

resource "aws_cognito_user_in_group" "editor_mapping" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  group_name   = aws_cognito_user_group.editor.name
  username     = aws_cognito_user.editor_user.username
}

resource "aws_cognito_user_in_group" "viewer_mapping" {
  user_pool_id = aws_cognito_user_pool.task_users.id
  group_name   = aws_cognito_user_group.viewer.name
  username     = aws_cognito_user.viewer_user.username
}

# -------------------------------
# IAM Role for Lambda
# -------------------------------
resource "aws_iam_role" "lambda_role" {
  name = "lambda_task_role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

# Attach policies
resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_dynamodb_policy" {
  name = "lambda-dynamodb-policy"
  role = aws_iam_role.lambda_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:Query",
          "dynamodb:UpdateItem",
          "dynamodb:DeleteItem"
        ]
        Resource = [aws_dynamodb_table.tasks.arn]
      }
    ]
  })
}

# -------------------------------
# Lambda Function
# -------------------------------
resource "aws_lambda_function" "task_lambda" {
  function_name = "task-manager-handler"
  filename      = "lambda.zip"
  handler       = "app.lambda_handler"
  runtime       = "python3.11"
  role          = aws_iam_role.lambda_role.arn
  timeout       = 10
  source_code_hash = filebase64sha256("lambda.zip")
  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.tasks.name
    }
  }
}

# -------------------------------
# API Gateway - Secure with Cognito
# -------------------------------
resource "aws_apigatewayv2_api" "api" {
  name          = "task-api"
  protocol_type = "HTTP"
}

# Cognito JWT Authorizer
resource "aws_apigatewayv2_authorizer" "cognito_auth" {
  api_id           = aws_apigatewayv2_api.api.id
  name             = "CognitoAuthorizer"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.task_client.id]
    issuer   = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.task_users.id}"
  }
}

# Lambda integration
resource "aws_apigatewayv2_integration" "lambda_integration" {
  api_id                  = aws_apigatewayv2_api.api.id
  integration_type        = "AWS_PROXY"
  integration_uri         = aws_lambda_function.task_lambda.invoke_arn
  payload_format_version  = "2.0"
}

# Protected route with Cognito authorizer
resource "aws_apigatewayv2_route" "post_task" {
  api_id    = aws_apigatewayv2_api.api.id
  route_key = "POST /tasks"
  target    = "integrations/${aws_apigatewayv2_integration.lambda_integration.id}"

  authorizer_id         = aws_apigatewayv2_authorizer.cognito_auth.id
  authorization_type    = "JWT"
}

resource "aws_apigatewayv2_stage" "dev" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = var.env
  auto_deploy = true
}

# Lambda permission to be invoked by API Gateway
resource "aws_lambda_permission" "apigw_permission" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.task_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api.execution_arn}/*/*"
}



