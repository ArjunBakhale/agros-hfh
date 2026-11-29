import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync } from "node:fs";
// ELB encrypts to registered targets. Target membership is controlled by ECS and security groups.
export function targetTls() {
  const dir = "/tmp/agros-task-tls";
  mkdirSync(dir, { mode: 0o700, recursive: true });
  const key = dir + "/key.pem",
    cert = dir + "/cert.pem";
  execFileSync(
    "openssl",
    [
      "req",
      "-x509",
      "-newkey",
      "ec",
      "-pkeyopt",
      "ec_paramgen_curve:P-256",
      "-nodes",
      "-days",
      "365",
      "-subj",
      "/CN=localhost",
      "-addext",
      "subjectAltName=DNS:localhost,IP:127.0.0.1",
      "-keyout",
      key,
      "-out",
      cert,
    ],
    { stdio: "ignore" },
  );
  return { key: readFileSync(key), cert: readFileSync(cert) };
}
