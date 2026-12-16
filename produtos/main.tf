resource "aws_iam_role" "produtos" {
  name = "${var.projeto}-produtos"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "apigateway.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "produtos" {
  role = aws_iam_role.produtos.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:Scan", "dynamodb:GetItem", "dynamodb:UpdateItem"], Resource = aws_dynamodb_table.produtos.arn },
      { Effect = "Allow", Action = "states:StartSyncExecution", Resource = aws_sfn_state_machine.cadastro.arn },
    ]
  })
}

resource "aws_iam_role" "cadastro" {
  name = "${var.projeto}-cadastro-produto"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "states.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "cadastro" {
  role = aws_iam_role.cadastro.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["dynamodb:UpdateItem", "dynamodb:PutItem"], Resource = aws_dynamodb_table.produtos.arn }]
  })
}

resource "aws_sfn_state_machine" "cadastro" {
  name     = "${var.projeto}-cadastro-produto"
  type     = "EXPRESS"
  role_arn = aws_iam_role.cadastro.arn
  definition = jsonencode({
    QueryLanguage = "JSONata"
    StartAt       = "GerarId"
    States = {
      GerarId = {
        Type     = "Task"
        Resource = "arn:aws:states:::dynamodb:updateItem"
        Arguments = {
          TableName                 = aws_dynamodb_table.produtos.name
          Key                       = { id = { N = "0" } }
          UpdateExpression          = "ADD ultimo :um"
          ExpressionAttributeValues = { ":um" = { N = "1" } }
          ReturnValues              = "UPDATED_NEW"
        }
        Assign = { novo = "{% $merge([{'id': $number($states.result.Attributes.ultimo.N)}, $states.input]) %}" }
        Next   = "Gravar"
      }
      Gravar = {
        Type     = "Task"
        Resource = "arn:aws:states:::dynamodb:putItem"
        Arguments = {
          TableName = aws_dynamodb_table.produtos.name
          Item = {
            id      = { N = "{% $string($novo.id) %}" }
            nome    = { S = "{% $novo.nome %}" }
            preco   = { N = "{% $string($novo.preco) %}" }
            estoque = { N = "{% $string($novo.estoque) %}" }
          }
        }
        Output = "{% {'status': 201, 'corpo': $string($novo)} %}"
        End    = true
      }
    }
  })
}

locals {
  produto_json = "{\"id\":$i.id.N,\"nome\":\"$util.escapeJavaScript($i.nome.S)\",\"preco\":$i.preco.N,\"estoque\":$i.estoque.N}"
  produtos_fora = {
    padrao   = "[45]\\d{2}"
    template = "{\"erro\":\"serviço de produtos indisponível\"}"
  }
  rotas = {
    "GET produtos" = {
      recurso = "produtos"
      uri     = "arn:aws:apigateway:${var.region}:dynamodb:action/Scan"
      papel   = aws_iam_role.produtos.arn
      modelo  = null
      pedido  = "{\"TableName\":\"$stageVariables.tabelaProdutos\",\"FilterExpression\":\"attribute_exists(nome)\"}"
      respostas = {
        "200" = { padrao = null, template = "[#foreach($i in $input.path('$.Items'))${local.produto_json}#if($foreach.hasNext),#end#end]" }
        "503" = local.produtos_fora
      }
    }
    "GET produtos/{id}" = {
      recurso = "produtos/{id}"
      uri     = "arn:aws:apigateway:${var.region}:dynamodb:action/GetItem"
      papel   = aws_iam_role.produtos.arn
      modelo  = null
      pedido  = "{\"TableName\":\"$stageVariables.tabelaProdutos\",\"Key\":{\"id\":{\"N\":\"$util.escapeJavaScript($input.params('id'))\"}}}"
      respostas = {
        "200" = { padrao = null, template = "#set($i = $input.path('$.Item'))#if(\"$!i.nome.S\" == \"\")#set($context.responseOverride.status = 404){\"erro\":\"produto não encontrado\"}#else${local.produto_json}#end" }
        "503" = local.produtos_fora
      }
    }
    "POST produtos" = {
      recurso = "produtos"
      uri     = "arn:aws:apigateway:${var.region}:states:action/StartSyncExecution"
      papel   = aws_iam_role.produtos.arn
      modelo = {
        required = ["nome", "preco", "estoque"]
        properties = {
          nome    = { type = "string", minLength = 1 }
          preco   = { type = "number", minimum = 0.01 }
          estoque = { type = "integer", minimum = 0 }
        }
      }
      pedido = "{\"stateMachineArn\":\"${aws_sfn_state_machine.cadastro.arn}\",\"input\":\"$util.escapeJavaScript($input.json('$'))\"}"
      respostas = {
        "200" = { padrao = null, template = "#if($input.path('$.status') == \"SUCCEEDED\")#set($o = $util.parseJson($input.path('$.output')))#set($context.responseOverride.status = $o.status)$o.corpo#else#set($context.responseOverride.status = 503)${local.produtos_fora.template}#end" }
      }
    }
    "POST produtos/{id}/baixa" = {
      recurso = "produtos/{id}/baixa"
      uri     = "arn:aws:apigateway:${var.region}:dynamodb:action/UpdateItem"
      papel   = aws_iam_role.produtos.arn
      iam     = true
      modelo = {
        required   = ["quantidade"]
        properties = { quantidade = { type = "integer", minimum = 1 } }
      }
      pedido = "{\"TableName\":\"$stageVariables.tabelaProdutos\",\"Key\":{\"id\":{\"N\":\"$util.escapeJavaScript($input.params('id'))\"}},\"UpdateExpression\":\"SET estoque = estoque - :q\",\"ConditionExpression\":\"attribute_exists(nome) AND estoque >= :q\",\"ExpressionAttributeValues\":{\":q\":{\"N\":\"$input.path('$.quantidade')\"}},\"ReturnValues\":\"ALL_NEW\"}"
      respostas = {
        "200" = { padrao = null, template = "#set($i = $input.path('$.Attributes'))${local.produto_json}" }
        "409" = { padrao = "400", template = "{\"erro\":\"estoque insuficiente\"}" }
        "503" = { padrao = "5\\d{2}", template = local.produtos_fora.template }
      }
    }
  }
}
