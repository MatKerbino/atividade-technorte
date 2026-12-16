resource "aws_dynamodb_table" "produtos" {
  name         = "${var.projeto}-produtos"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"
  attribute {
    name = "id"
    type = "N"
  }
}

locals {
  itens_iniciais = {
    "0" = { id = { N = "0" }, ultimo = { N = "3" } }
    "1" = { id = { N = "1" }, nome = { S = "Teclado" }, preco = { N = "250" }, estoque = { N = "10" } }
    "2" = { id = { N = "2" }, nome = { S = "Mouse" }, preco = { N = "90" }, estoque = { N = "25" } }
    "3" = { id = { N = "3" }, nome = { S = "Monitor 24" }, preco = { N = "899.9" }, estoque = { N = "5" } }
  }
}

resource "aws_dynamodb_table_item" "inicial" {
  for_each   = local.itens_iniciais
  table_name = aws_dynamodb_table.produtos.name
  hash_key   = "id"
  item       = jsonencode(each.value)
  lifecycle {
    ignore_changes = [item]
  }
}
