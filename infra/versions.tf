terraform {
  required_version = ">= 1.5"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0"
    }
  }
}

# Usa ~/.oci/config; las credenciales nunca van en el repo.
provider "oci" {
  config_file_profile = var.oci_profile
  region              = var.region
}
