# Environments

How a project declares what it needs, how a machine binds a work context to it, and what is checked at session start.

- [Environment declaration](environment-declaration.md): The block in a repository's policy file that names what the project needs to run and deploy, and never a value.
- [Work-context file](work-context-file.md): The private TOML that states a work context's rules, how a machine binds it to a directory, and the two things that read it.
- [Session preflight](session-preflight.md): The check, at the start of a session, that the AWS environment matches what the bound work context allows.
