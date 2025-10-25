output "api_url" {
  value = aws_apigatewayv2_stage.dev.invoke_url
}

output "cognito_user_pool_id" {
  value = aws_cognito_user_pool.task_users.id
}

output "cognito_client_id" {
  value = aws_cognito_user_pool_client.task_client.id
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.tasks.name
}

output "api_endpoint" {
  value = aws_apigatewayv2_stage.dev.invoke_url
}

output "user_pool_id" {
  value = aws_cognito_user_pool.task_users.id
}

output "client_id" {
  value = aws_cognito_user_pool_client.task_client.id
}

output "cognito_groups" {
  value = [
    aws_cognito_user_group.admin.name,
    aws_cognito_user_group.editor.name,
    aws_cognito_user_group.viewer.name
  ]
}

output "test_users" {
  value = {
    admin  = aws_cognito_user.admin_user.username
    editor = aws_cognito_user.editor_user.username
    viewer = aws_cognito_user.viewer_user.username
  }
}

output "cognito_issuer_url" {
  value = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.task_users.id}"
}

output "jwt_expected_audience" {
  value = aws_cognito_user_pool_client.task_client.id
}
