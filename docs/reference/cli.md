# CLI

Use `just` to run common tasks.

```sh
just --list
```

| Command | Purpose |
| --- | --- |
| `cd infra/ENV && just plan` | Preview Terragrunt changes |
| `cd infra/ENV && just deploy` | Deploy the lab and configure services |
| `just user create ENV NAME "FULL NAME" EMAIL [GROUPS]` | Create a user and print an enrollment link; optional groups are comma-separated |
| `just user reset ENV NAME` | Print a credential reset link for an existing user |
| `just user groups ENV NAME GROUPS` | Set access groups (`users` is implicit) |
| `just test` | Run local checks |
| `just lint` | Check Go and infrastructure code |
| `just fmt` | Format code |
| `just docs` | Preview the documentation |

See the [testing reference](testing.md) for integration tests and benchmarks.
