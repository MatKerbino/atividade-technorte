resource "aws_dynamodb_table" "pedidos" {
  name         = "${var.projeto}-pedidos"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"
  attribute {
    name = "id"
    type = "N"
  }
}

locals {
  itens_iniciais = {
    "0" = { id = { N = "0" }, ultimo = { N = "0" } }
  }
}

resource "aws_dynamodb_table_item" "inicial" {
  for_each   = local.itens_iniciais
  table_name = aws_dynamodb_table.pedidos.name
  hash_key   = "id"
  item       = jsonencode(each.value)
  lifecycle {
    ignore_changes = [item]
  }
}
