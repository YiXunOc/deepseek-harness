import { expect, it, vi } from 'vitest'
import { configureWindowsGpuPolicy } from '../src/gpu-policy.ts'

it('disables Electron GPU acceleration on Windows only', () => {
  const commandLine = { appendSwitch: vi.fn() }

  configureWindowsGpuPolicy(commandLine, 'win32')
  expect(commandLine.appendSwitch).toHaveBeenCalledOnce()
  expect(commandLine.appendSwitch).toHaveBeenCalledWith('disable-gpu')
})

it('leaves non-Windows graphics policy unchanged', () => {
  const commandLine = { appendSwitch: vi.fn() }

  configureWindowsGpuPolicy(commandLine, 'linux')
  configureWindowsGpuPolicy(commandLine, 'darwin')
  expect(commandLine.appendSwitch).not.toHaveBeenCalled()
})
