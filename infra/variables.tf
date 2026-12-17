variable "oci_profile" {
  type    = string
  default = "DEFAULT"
}

variable "region" {
  type        = string
  description = "Región home del tenancy (la capa gratuita solo aplica allí)."
}

variable "compartment_ocid" {
  type = string
}

variable "my_ip_cidr" {
  type        = string
  description = "Tu IP pública en formato x.x.x.x/32. Es el único origen con acceso SSH."
  validation {
    condition     = can(cidrhost(var.my_ip_cidr, 0)) && endswith(var.my_ip_cidr, "/32")
    error_message = "Debe ser una sola IP (/32)."
  }
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "availability_domain_index" {
  type        = number
  default     = 0
  description = "Cambia este índice si aparece 'Out of host capacity'."
}

variable "ocpus" {
  type    = number
  default = 2
  validation {
    condition     = var.ocpus <= 2
    error_message = "La capa Always Free permite máximo 2 OCPU A1."
  }
}

variable "memory_gb" {
  type    = number
  default = 12
  validation {
    condition     = var.memory_gb <= 12
    error_message = "La capa Always Free permite máximo 12 GB en A1."
  }
}
