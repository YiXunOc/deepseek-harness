/** Decide whether the Desktop Host should mount its native shared-texture service. */
export function shouldLoadSharedTexture(environment: NodeJS.ProcessEnv = process.env): boolean {
  return environment.DSH_DISABLE_SHARED_TEXTURE !== '1'
}
