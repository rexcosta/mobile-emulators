import Foundation
@testable import SimulatorWrapper

/// What the simctl of Xcode 27.2 printed, trimmed, and with other paths and UDIDs.
enum Fixtures {
    /// `simctl list -j`. The keys that the client doesn't read are left in on the first ones only. iOS 9.3 and visionOS 2.0
    /// were removed from this Mac, and so was the model of one device.
    static let list = #"""
        {
          "devicetypes" : [
            {
              "productFamily" : "iPhone",
              "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone 17 Pro.simdevicetype",
              "maxRuntimeVersion" : 4294967295,
              "maxRuntimeVersionString" : "65535.255.255",
              "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
              "modelIdentifier" : "iPhone18,1",
              "minRuntimeVersionString" : "26.0.0",
              "minRuntimeVersion" : 1703936,
              "name" : "iPhone 17 Pro"
            }
          ],
          "runtimes" : [
            {
              "isAvailable" : true,
              "version" : "26.2",
              "isInternal" : false,
              "buildversion" : "23C54",
              "supportedArchitectures" : [
                "arm64"
              ],
              "supportedDeviceTypes" : [
                {
                  "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone 17 Pro.simdevicetype",
                  "name" : "iPhone 17 Pro",
                  "productFamily" : "iPhone",
                  "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
                }
              ],
              "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-26-2",
              "platform" : "iOS",
              "name" : "iOS 26.2"
            },
            { "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-27-0", "name" : "iOS 27.0" },
            { "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-27-2", "name" : "iOS 27.2" },
            { "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4", "name" : "iOS 27.2" }
          ],
          "devices" : {
            "com.apple.CoreSimulator.SimRuntime.xrOS-2-0" : [
              {
                "availabilityError" : "runtime profile not found using “System” match policy",
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000008\/data",
                "udid" : "00000000-0000-0000-0000-000000000008",
                "isAvailable" : false,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.Apple-Vision-Pro",
                "state" : "Shutdown",
                "name" : "Apple Vision Pro"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-2" : [
              {
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000003\/data",
                "dataPathSize" : 1454379008,
                "logPath" : "\/Users\/me\/Library\/Logs\/CoreSimulator\/00000000-0000-0000-0000-000000000003",
                "udid" : "00000000-0000-0000-0000-000000000003",
                "lastUsedAt" : "2026-01-08T23:25:00Z",
                "isAvailable" : true,
                "logPathSize" : 167936,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro",
                "state" : "Booted",
                "name" : "iPhone 17 Pro"
              },
              {
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000002\/data",
                "udid" : "00000000-0000-0000-0000-000000000002",
                "isAvailable" : true,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-17",
                "state" : "Booting",
                "name" : "iPhone 9"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0" : [
              {
                "availabilityError" : "device type profile not found",
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000004\/data",
                "udid" : "00000000-0000-0000-0000-000000000004",
                "isAvailable" : false,
                "state" : "Shutdown",
                "name" : "Gone model"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-1" : [

            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4" : [
              {
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000007\/data",
                "udid" : "00000000-0000-0000-0000-000000000007",
                "isAvailable" : true,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-Duo",
                "state" : "Creating",
                "name" : "Duo"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-2" : [
              {
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000006\/data",
                "udid" : "00000000-0000-0000-0000-000000000006",
                "isAvailable" : true,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro",
                "state" : "Shutting Down",
                "name" : "iPhone 18 Pro"
              },
              {
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000005\/data",
                "udid" : "00000000-0000-0000-0000-000000000005",
                "isAvailable" : true,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro",
                "state" : "Shutdown",
                "name" : "iPhone 18 Pro"
              }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-9-3" : [
              {
                "availabilityError" : "runtime profile not found using “System” match policy",
                "dataPath" : "\/Users\/me\/Library\/Developer\/CoreSimulator\/Devices\/00000000-0000-0000-0000-000000000001\/data",
                "udid" : "00000000-0000-0000-0000-000000000001",
                "isAvailable" : false,
                "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-6s",
                "state" : "Shutdown",
                "name" : "Old one"
              }
            ]
          },
          "pairs" : {

          }
        }
        """#

    /// `list`, after its booted device was shut down.
    static let listAfterShutdown = list.replacingOccurrences(of: #""Booted""#, with: #""Shutdown""#)

    /// `list`, with its iPhone Duo booted too.
    static let listWithDuo = list.replacingOccurrences(of: #""Creating""#, with: #""Booted""#)

    /// The device of `list` that is booted.
    static let booted = device(3)
    /// The iPhone Duo of `listWithDuo`.
    static let duo = device(7)
    /// The number of a device in `list`.
    static func device(_ number: Int) -> UUID { UUID(uuidString: "00000000-0000-0000-0000-00000000000\(number)")! }

    /// `simctl listapps`. The keys that the client doesn't read are left in on the first app only. That app has no files of
    /// its own.
    static let apps = #"""
        {
            "com.apple.Preferences" =     {
                ApplicationType = System;
                Bundle = "file:///Runtimes/iOS%2027.2.simruntime/Contents/Resources/RuntimeRoot/Applications/Preferences.app/";
                CFBundleDisplayName = Settings;
                CFBundleExecutable = Preferences;
                CFBundleIdentifier = "com.apple.Preferences";
                CFBundleName = Settings;
                CFBundleShortVersionString = "1.0";
                CFBundleVersion = "2027.1.9.100";
                GroupContainers =         {
                };
                IsAppClip = 0;
                IsDeveloperApp = 0;
                IsFirstParty = 1;
                IsHidden = 0;
                IsRemovable = 0;
                Path = "/Runtimes/iOS 27.2.simruntime/Contents/Resources/RuntimeRoot/Applications/Preferences.app";
                SBAppTags =         (
                );
            };
            "com.apple.mobilesafari" =     {
                ApplicationType = System;
                CFBundleDisplayName = Safari;
                CFBundleName = MobileSafari;
                DataContainer = "file:///Users/me/My%20devices/data/Containers/Data/Application/3D5C5AC1-3835-4818-B2CE-527AE21F798E/";
                GroupContainers =         {
                    "group.com.apple.BrowserKit" = "file:///Users/me/My%20devices/data/Containers/Shared/AppGroup/3A9CE77B-A392-4A8F-B01E-4567599DE6DC/";
                    "group.com.apple.tipsnext" = "file:///Users/me/My%20devices/data/Containers/Shared/AppGroup/04FCC357-70AD-40A4-AD9C-F5E1D934A4F1/";
                };
            };
            "com.example.two" =     {
                ApplicationType = User;
                CFBundleDisplayName = "Caf\U00e9 \U201cit's\U201d \U2713 \Ud83c\Udf89 = {a;b}";
                CFBundleName = Two;
                DataContainer = "file:///Users/me/My%20devices/data/Containers/Data/Application/E512FBF1-5E61-46A4-8B33-E0A1B98A4F87/";
                GroupContainers =         {
                };
            };
            "com.example.one" =     {
                ApplicationType = User;
                CFBundleDisplayName = "Caf\U00e9 \U201cit's\U201d \U2713 \Ud83c\Udf89 = {a;b}";
                CFBundleName = One;
                DataContainer = "file:///Users/me/My%20devices/data/Containers/Data/Application/99BF8F08-0B5C-4528-9C3B-F67D31A80402/";
                GroupContainers =         {
                    "group.com.example.shared" = "file:///Users/me/My%20devices/data/Containers/Shared/AppGroup/FB7B9B35-A478-4CE6-BDAB-4AD71EF199D8/";
                };
            };
        }
        """#

    // Failures, on standard error. The exit code is the code in the report, cut to a byte: 405 gives 149.
    static let wrongState = """
        An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):
        Unable to shutdown device in current state: Shutdown

        """
    static let bootedMeanwhile = """
        Device boot failed
        An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):
        Unable to boot device in current state: Booted

        """
    static let noRuntime = """
        Device boot failed
        An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=2):
        Unable to boot device because we cannot determine the runtime bundle.
        No such file or directory

        """
    static let noApp = """
        An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=2):
        The operation couldn’t be completed. No such file or directory
        No such file or directory

        """
    /// A recorder whose device was shut down, when it is told to stop.
    static let screenWentAway = """
        Note: No display specified. Defaulting to display: 76D7FBD1-DCD3-44EB-8500-C14BF69F545B (screenID: 1, name: LCD)
        Recording started

        Error stopping video recorder: Error Domain=NSPOSIXErrorDomain Code=22 "Invalid argument" (Invalid connection UUID specified.) UserInfo={NSDebugDescription=Invalid connection UUID specified., connectionUUID=F13CA480-CCB5-439E-9CE7-67C94D3AE08A}.

        """
    static let noDevice = "Invalid device: 11111111-2222-3333-4444-555555555555\n"

    /// Of `spawn`, for a tool that the device doesn't have.
    static let noTool = """
        An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=2):
        The operation couldn’t be completed. No such file or directory
        No such file or directory

        """
    /// Of `spawn`, for a device that is shut down.
    static let spawnWithoutDevice = """
        An error was encountered processing the command (domain=com.apple.CoreSimulator.SimError, code=405):
        Process spawn via launchd failed because device is not booted.
        Underlying error (domain=com.apple.SimLaunchHostService.RequestError, code=3):
        \tBad or unknown session: com.apple.CoreSimulator.SimDevice.00000000-0000-0000-0000-000000000003

        """
}
