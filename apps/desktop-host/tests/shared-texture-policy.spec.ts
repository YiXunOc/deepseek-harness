import { expect, it } from 'vitest'
import { shouldLoadSharedTexture } from '../src/shared-texture-policy.ts'

it('loads shared texture by default', () => {
  expect(shouldLoadSharedTexture({})).toBe(true)
})

it('skips shared texture only for the explicit diagnostic flag', () => {
  expect(shouldLoadSharedTexture({ DSH_DISABLE_SHARED_TEXTURE: '1' })).toBe(false)
  expect(shouldLoadSharedTexture({ DSH_DISABLE_SHARED_TEXTURE: '0' })).toBe(true)
})
