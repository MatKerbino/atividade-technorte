resource "aws_iam_role" "pedidos" {
  name = "${var.projeto}-pedidos"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "apigateway.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "pedidos" {
  role = aws_iam_role.pedidos.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:Scan", "dynamodb:GetItem"], Resource = aws_dynamodb_table.pedidos.arn },
      { Effect = "Allow", Action = "states:StartSyncExecution", Resource = aws_sfn_state_machine.pedido.arn },
    ]
  })
}

resource "aws_iam_role" "fluxo" {
  name = "${var.projeto}-fluxo-pedido"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "states.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "fluxo" {
  role = aws_iam_role.fluxo.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:UpdateItem", "dynamodb:PutItem"], Resource = aws_dynamodb_table.pedidos.arn },
      { Effect = "Allow", Action = "execute-api:Invoke", Resource = ["${var.api.execution_arn}/${var.api.estagio}/GET/produtos/*", "${var.api.execution_arn}/${var.api.estagio}/POST/produtos/*/baixa"] },
    ]
  })
}

locals {
  resposta = { for codigo, erro in { "404" = "produto não encontrado", "409" = "estoque insuficiente", "503" = "serviço de produtos indisponível" } :
    codigo => { Type = "Pass", Output = { status = tonumber(codigo), corpo = jsonencode({ erro = erro }) }, End = true }
  }
}

resource "aws_sfn_state_machine" "pedido" {
  name     = "${var.projeto}-pedido"
  type     = "EXPRESS"
  role_arn = aws_iam_role.fluxo.arn
  definition = jsonencode({
    QueryLanguage = "JSONata"
    StartAt       = "ConsultarProduto"
    States = {
      ConsultarProduto = {
        Type     = "Task"
        Resource = "arn:aws:states:::apigateway:invoke"
        Arguments = {
          ApiEndpoint = var.api.endpoint
          Method      = "GET"
          Stage       = var.api.estagio
          Path        = "{% 'produtos/' & $states.input.produtoId %}"
        }
        Assign = { pedido = "{% $states.input %}", produto = "{% $states.result.ResponseBody %}" }
        Catch = [
          { ErrorEquals = ["ApiGateway.404"], Next = "Erro404" },
          { ErrorEquals = ["States.ALL"], Next = "Erro503" },
        ]
        Next = "BaixarEstoque"
      }
      BaixarEstoque = {
        Type     = "Task"
        Resource = "arn:aws:states:::apigateway:invoke"
        Arguments = {
          ApiEndpoint = var.api.endpoint
          Method      = "POST"
          Stage       = var.api.estagio
          Path        = "{% 'produtos/' & $pedido.produtoId & '/baixa' %}"
          Headers     = { "Content-Type" = ["application/json"] }
          RequestBody = { quantidade = "{% $pedido.quantidade %}" }
          AuthType    = "IAM_ROLE"
        }
        Catch = [
          { ErrorEquals = ["ApiGateway.409"], Next = "Erro409" },
          { ErrorEquals = ["States.ALL"], Next = "Erro503" },
        ]
        Next = "GerarId"
      }
      GerarId = {
        Type     = "Task"
        Resource = "arn:aws:states:::dynamodb:updateItem"
        Arguments = {
          TableName                 = aws_dynamodb_table.pedidos.name
          Key                       = { id = { N = "0" } }
          UpdateExpression          = "ADD ultimo :um"
          ExpressionAttributeValues = { ":um" = { N = "1" } }
          ReturnValues              = "UPDATED_NEW"
        }
        Assign = {
          novo = "{% {'id': $number($states.result.Attributes.ultimo.N), 'produtoId': $pedido.produtoId, 'produto': $produto.nome, 'quantidade': $pedido.quantidade, 'total': $round($produto.preco * $pedido.quantidade, 2)} %}"
        }
        Next = "Gravar"
      }
      Gravar = {
        Type     = "Task"
        Resource = "arn:aws:states:::dynamodb:putItem"
        Arguments = {
          TableName = aws_dynamodb_table.pedidos.name
          Item = {
            id         = { N = "{% $string($novo.id) %}" }
            produtoId  = { N = "{% $string($novo.produtoId) %}" }
            produto    = { S = "{% $novo.produto %}" }
            quantidade = { N = "{% $string($novo.quantidade) %}" }
            total      = { N = "{% $string($novo.total) %}" }
          }
        }
        Output = "{% {'status': 201, 'corpo': $string($novo)} %}"
        End    = true
      }
      Erro404 = local.resposta["404"]
      Erro409 = local.resposta["409"]
      Erro503 = local.resposta["503"]
    }
  })
}

locals {
  pedido_json = "{\"id\":$i.id.N,\"produtoId\":$i.produtoId.N,\"produto\":\"$util.escapeJavaScript($i.produto.S)\",\"quantidade\":$i.quantidade.N,\"total\":$i.total.N}"
  rotas = {
    "GET pedidos" = {
      recurso = "pedidos"
      uri     = "arn:aws:apigateway:${var.region}:dynamodb:action/Scan"
      papel   = aws_iam_role.pedidos.arn
      modelo  = null
      pedido  = jsonencode({ TableName = aws_dynamodb_table.pedidos.name, FilterExpression = "attribute_exists(produto)" })
      respostas = {
        "200" = { padrao = null, template = "[#foreach($i in $input.path('$.Items'))${local.pedido_json}#if($foreach.hasNext),#end#end]" }
      }
    }
    "GET pedidos/{id}" = {
      recurso = "pedidos/{id}"
      uri     = "arn:aws:apigateway:${var.region}:dynamodb:action/GetItem"
      papel   = aws_iam_role.pedidos.arn
      modelo  = null
      pedido  = "{\"TableName\":\"${aws_dynamodb_table.pedidos.name}\",\"Key\":{\"id\":{\"N\":\"$util.escapeJavaScript($input.params('id'))\"}}}"
      respostas = {
        "200" = { padrao = null, template = "#set($i = $input.path('$.Item'))#if(\"$!i.produto.S\" == \"\")#set($context.responseOverride.status = 404){\"erro\":\"pedido não encontrado\"}#else${local.pedido_json}#end" }
        "404" = { padrao = "400", template = "{\"erro\":\"pedido não encontrado\"}" }
      }
    }
    "POST pedidos" = {
      recurso = "pedidos"
      uri     = "arn:aws:apigateway:${var.region}:states:action/StartSyncExecution"
      papel   = aws_iam_role.pedidos.arn
      modelo = {
        required = ["produtoId", "quantidade"]
        properties = {
          produtoId  = { type = "integer", minimum = 1 }
          quantidade = { type = "integer", minimum = 1 }
        }
      }
      pedido = "{\"stateMachineArn\":\"${aws_sfn_state_machine.pedido.arn}\",\"input\":\"$util.escapeJavaScript($input.json('$'))\"}"
      respostas = {
        "200" = { padrao = null, template = "#if($input.path('$.status') == \"SUCCEEDED\")#set($o = $util.parseJson($input.path('$.output')))#set($context.responseOverride.status = $o.status)$o.corpo#else#set($context.responseOverride.status = 500){\"erro\":\"falha ao registrar o pedido\"}#end" }
      }
    }
  }
}
