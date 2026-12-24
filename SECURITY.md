# Security

## Reporting

Do not open a public issue for a security problem. Contact the repository
maintainer privately instead, and include:

- the affected version or commit,
- reproduction steps,
- any relevant logs with secrets, keys, and container contents removed.

Expect an acknowledgement rather than a fixed SLA: this is a small project
maintained in spare time.

## Scope

The framework itself only reads and writes files inside the directory the host
points it at, and it opens a network listener only when the user starts the FTP
service. The things worth reporting are defects in that boundary — for example a
path traversal that escapes the configured root, a crash reachable from a
malformed FTP command, or a way to start the service without the host asking for
it.

## The FTP service is not secure by design

Be clear-eyed about what it is: an unencrypted FTP server for moving files
around during development.

- Credentials and file contents travel in plain text.
- The listener binds all interfaces on the device.
- The default credentials (`agb` / `agb`) are public and shared by every install.
- Write operations are enabled: `STOR`, `APPE`, `DELE`, `RMD`, `RNFR`/`RNTO`.

Anyone who can reach the port can read and modify the exposed directory while
the service is running. Treat it as a local debugging aid:

- start it only on a trusted network, and stop it when you are done,
- change the credentials before starting if the network is not exclusively yours,
- ship it in debug or internal builds only,
- never point it at a directory that holds real user data.

Weaknesses that follow from these documented design choices are not security
vulnerabilities. A defect that lets someone reach the service or the container
*without* the host's involvement is.
