variable "region" {
  description = "Região AWS onde o protótipo sobe."
  type        = string
  default     = "us-east-1"
}

variable "projeto" {
  description = "Prefixo dos nomes dos recursos."
  type        = string
  default     = "technorte"
}

variable "url_api" {
  description = "Formato do endereço do API Gateway; %s recebe o id da API."
  type        = string
  default     = "https://%s.execute-api.us-east-1.amazonaws.com"
}

variable "endpoint_invocacao" {
  description = "Formato do ApiEndpoint usado pelo Step Functions para chamar o API Gateway; %s recebe o id da API."
  type        = string
  default     = "%s.execute-api.us-east-1.amazonaws.com"
}
