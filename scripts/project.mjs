// Standalone consumer entry for the shared scenario CLI. npm scripts run at the site root.
import { existsSync } from 'node:fs'
import path from 'node:path'
import { spawnSync } from 'node:child_process'

const [command, ...args] = process.argv.slice(2)
if (!['plan', 'check-manifest', 'run', 'check-evidence', 'import-evidence'].includes(command)) {
  throw new Error('Expected a scenario command. Remote publication is a separate Actions job.')
}
const root = process.cwd()
const cli = path.resolve(process.env.HELLO_DOCKER_HOME || '../hello-docker', 'bin/hello-docker.mjs')
if (!existsSync(cli)) throw new Error('Set HELLO_DOCKER_HOME to the hello-docker checkout.')
const result = spawnSync(process.execPath, [cli, command, '--root', root, ...args], { stdio: 'inherit', windowsHide: true })
if (result.error) throw result.error
process.exitCode = result.status ?? 1
