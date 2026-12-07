# Security

## Reporting

Please report vulnerabilities privately through the repository's **Security → Report a vulnerability** page,
not in a public issue.

## Scope

Of most interest: anything that makes Broomwise delete something the user did not choose or a protected
location, run code from file names, app metadata or launch-agent files, or lend its permissions to another process.

## Known limitations

- A process already running as you could swap a folder for a symlink between the safety check and the delete.
- An app declares its own bundle ID and name. Review the uninstall list before confirming.
- Builds you make yourself are not notarized by Apple.
