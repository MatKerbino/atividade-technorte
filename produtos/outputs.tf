output "rotas" {
  description = "Rotas do Serviço de Produtos, montadas pelo API Gateway."
  value       = local.rotas
}

output "tabela" {
  description = "Nome da tabela do Serviço de Produtos."
  value       = aws_dynamodb_table.produtos.name
}
