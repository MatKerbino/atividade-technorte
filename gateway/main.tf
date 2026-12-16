resource "aws_api_gateway_rest_api" "this" {
  name = var.projeto
}

locals {
  api_id  = aws_api_gateway_rest_api.this.id
  estagio = "api"
  api_url = "${format(var.url_api, local.api_id)}/${local.estagio}"
  aws_uri = "arn:aws:apigateway:${var.region}"
  rotas   = merge(module.produtos.rotas, module.pedidos.rotas)
  respostas = merge([for r, rota in local.rotas : {
    for codigo, resposta in rota.respostas : "${r} ${codigo}" => merge(resposta, { rota = r, codigo = codigo })
  }]...)
}

module "produtos" {
  source  = "../produtos"
  projeto = var.projeto
  region  = var.region
}

module "pedidos" {
  source  = "../pedidos"
  projeto = var.projeto
  region  = var.region
  api = {
    id            = local.api_id
    execution_arn = aws_api_gateway_rest_api.this.execution_arn
    estagio       = local.estagio
    endpoint      = format(var.endpoint_invocacao, local.api_id)
  }
}

locals {
  caminhos = [for r in values(local.rotas) : split("/", r.recurso)]
  nivel    = { for n in [1, 2, 3] : n => toset([for c in local.caminhos : join("/", slice(c, 0, n)) if length(c) >= n]) }
}

resource "aws_api_gateway_resource" "nivel1" {
  for_each    = local.nivel[1]
  rest_api_id = local.api_id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = each.key
}

resource "aws_api_gateway_resource" "nivel2" {
  for_each    = local.nivel[2]
  rest_api_id = local.api_id
  parent_id   = aws_api_gateway_resource.nivel1[dirname(each.key)].id
  path_part   = basename(each.key)
}

resource "aws_api_gateway_resource" "nivel3" {
  for_each    = local.nivel[3]
  rest_api_id = local.api_id
  parent_id   = aws_api_gateway_resource.nivel2[dirname(each.key)].id
  path_part   = basename(each.key)
}

locals {
  recursos = merge(
    { for k, r in aws_api_gateway_resource.nivel1 : k => r.id },
    { for k, r in aws_api_gateway_resource.nivel2 : k => r.id },
    { for k, r in aws_api_gateway_resource.nivel3 : k => r.id },
  )
}

resource "aws_api_gateway_request_validator" "corpo" {
  rest_api_id           = local.api_id
  name                  = "corpo"
  validate_request_body = true
}

resource "aws_api_gateway_model" "rota" {
  for_each     = { for r, rota in local.rotas : r => rota.modelo if rota.modelo != null }
  rest_api_id  = local.api_id
  name         = replace(title(replace(each.key, "/[^a-z]+/", " ")), " ", "")
  content_type = "application/json"
  schema       = jsonencode(merge({ "$schema" = "http://json-schema.org/draft-04/schema#", type = "object" }, each.value))
}

resource "aws_api_gateway_method" "rota" {
  for_each             = local.rotas
  rest_api_id          = local.api_id
  resource_id          = local.recursos[each.value.recurso]
  http_method          = split(" ", each.key)[0]
  authorization        = try(each.value.iam, false) ? "AWS_IAM" : "NONE"
  request_validator_id = each.value.modelo == null ? null : aws_api_gateway_request_validator.corpo.id
  request_models       = each.value.modelo == null ? null : { "application/json" = aws_api_gateway_model.rota[each.key].name }
}

resource "aws_api_gateway_integration" "rota" {
  for_each                = local.rotas
  rest_api_id             = local.api_id
  resource_id             = aws_api_gateway_method.rota[each.key].resource_id
  http_method             = aws_api_gateway_method.rota[each.key].http_method
  type                    = "AWS"
  integration_http_method = "POST"
  uri                     = each.value.uri
  credentials             = each.value.papel
  passthrough_behavior    = "NEVER"
  request_templates       = { "application/json" = each.value.pedido }
}

resource "aws_api_gateway_method_response" "rota" {
  for_each    = local.respostas
  rest_api_id = local.api_id
  resource_id = aws_api_gateway_method.rota[each.value.rota].resource_id
  http_method = aws_api_gateway_method.rota[each.value.rota].http_method
  status_code = each.value.codigo
}

resource "aws_api_gateway_integration_response" "rota" {
  for_each           = local.respostas
  rest_api_id        = local.api_id
  resource_id        = aws_api_gateway_method.rota[each.value.rota].resource_id
  http_method        = aws_api_gateway_method.rota[each.value.rota].http_method
  status_code        = aws_api_gateway_method_response.rota[each.key].status_code
  selection_pattern  = each.value.padrao
  response_templates = { "application/json" = each.value.template }
  depends_on         = [aws_api_gateway_integration.rota]
}

resource "aws_s3_bucket" "front" {
  bucket_prefix = "${var.projeto}-front-"
  force_destroy = true
}

resource "aws_s3_object" "front" {
  bucket       = aws_s3_bucket.front.id
  key          = "index.html"
  source       = "${path.module}/../front/index.html"
  etag         = filemd5("${path.module}/../front/index.html")
  content_type = "text/html; charset=utf-8"
}

resource "aws_iam_role" "front" {
  name = "${var.projeto}-front"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "apigateway.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "front" {
  role = aws_iam_role.front.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "s3:GetObject", Resource = "${aws_s3_bucket.front.arn}/index.html" }]
  })
}

resource "aws_api_gateway_method" "front" {
  rest_api_id   = local.api_id
  resource_id   = aws_api_gateway_rest_api.this.root_resource_id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "front" {
  rest_api_id             = local.api_id
  resource_id             = aws_api_gateway_method.front.resource_id
  http_method             = aws_api_gateway_method.front.http_method
  type                    = "AWS"
  integration_http_method = "GET"
  uri                     = "${local.aws_uri}:s3:path/${aws_s3_bucket.front.id}/index.html"
  credentials             = aws_iam_role.front.arn
}

resource "aws_api_gateway_method_response" "front" {
  rest_api_id         = local.api_id
  resource_id         = aws_api_gateway_method.front.resource_id
  http_method         = aws_api_gateway_method.front.http_method
  status_code         = "200"
  response_parameters = { "method.response.header.Content-Type" = true }
}

resource "aws_api_gateway_integration_response" "front" {
  rest_api_id         = local.api_id
  resource_id         = aws_api_gateway_method.front.resource_id
  http_method         = aws_api_gateway_method.front.http_method
  status_code         = aws_api_gateway_method_response.front.status_code
  response_parameters = { "method.response.header.Content-Type" = "integration.response.header.Content-Type" }
  depends_on          = [aws_api_gateway_integration.front]
}

resource "aws_api_gateway_gateway_response" "corpo_invalido" {
  rest_api_id        = local.api_id
  response_type      = "BAD_REQUEST_BODY"
  response_templates = { "application/json" = "{\"erro\":\"dados inválidos\"}" }
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = local.api_id
  triggers = {
    versao = sha1(jsonencode(local.rotas))
  }
  lifecycle {
    create_before_destroy = true
  }
  depends_on = [aws_api_gateway_integration_response.rota, aws_api_gateway_integration_response.front, aws_api_gateway_gateway_response.corpo_invalido]
}

resource "aws_api_gateway_stage" "this" {
  rest_api_id   = local.api_id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = local.estagio
  variables     = { tabelaProdutos = module.produtos.tabela }
}

resource "aws_api_gateway_method_settings" "limite" {
  rest_api_id = local.api_id
  stage_name  = aws_api_gateway_stage.this.stage_name
  method_path = "*/*"
  settings {
    throttling_rate_limit  = 20
    throttling_burst_limit = 50
  }
}
