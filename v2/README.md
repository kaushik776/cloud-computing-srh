# Platform v2: the build

The redesign from [docs/architecture/v2.md](../docs/architecture/v2.md), built next to v1 in the same Google Cloud project. Everything v2 creates has `v2` in its name and the label `platform = v2`, so it never touches v1's resources.

| Folder | What it creates | Terraform state |
|---|---|---|
| `bootstrap/` | The bucket that holds Terraform's state | A local file, the only one. If it's lost, import the bucket again |
| `platform/` | Everything else in v2 | In the bucket, under `v2/platform/` |

Run `bootstrap/` once, then `platform/`. In each, copy `terraform.tfvars.example` to `terraform.tfvars` first.
