variable "projeto" {
  description = "Prefixo dos nomes dos recursos."
  type        = string
}

variable "region" {
  description = "Região AWS."
  type        = string
}

variable "api" {
  description = "API Gateway pela qual o fluxo consulta o Serviço de Produtos."
  type = object({
    id            = string
    execution_arn = string
    estagio       = string
    endpoint      = string
  })
}
