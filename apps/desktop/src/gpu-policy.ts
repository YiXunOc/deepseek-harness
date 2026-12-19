/** Apply the Windows graphics workaround before Electron creates any GPU process. */

export interface DesktopCommandLine {
  appendSwitch(name: string): void
}

/** Disable Chromium GPU acceleration only on Windows Desktop launches. */
export function configureWindowsGpuPolicy(commandLine: DesktopCommandLine, platform: NodeJS.Platform): void {
  if (platform === 'win32') commandLine.appendSwitch('disable-gpu')
}
