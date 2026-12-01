/*
* Copyright © 2017-2018 Cloudveil Technology Inc.
* This Source Code Form is subject to the terms of the Mozilla Public
* License, v. 2.0. If a copy of the MPL was not distributed with this
* file, You can obtain one at http://mozilla.org/MPL/2.0/.
*/

using CloudVeil.Core.Windows.Util;
using CloudVeil.IPC;
using CloudVeilCore.Windows.Diversion;
using CloudVeilService.Platform;
using Filter.Platform.Common;
using Filter.Platform.Common.Util;
using FilterNativeWindows;
using FilterProvider.Common.Platform;
using FilterProvider.Common.Services;
using FilterProvider.Common.Util;
using Gui.CloudVeil.Util;
using Microsoft.Win32;
using NLog;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;
using System.Threading.Tasks;

namespace CloudVeilService.Services
{
    public class FilterServiceProvider
    {
        #region Windows Service API

        private CommonFilterServiceProvider provider;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetDllDirectory(string dllDirectory);

        public bool Start()
        {
            return Start(false);
        }

        /// <summary>
        /// 
        /// </summary>
        /// <param name="isTestRun"></param>
        /// <returns>This tells the service provider not to start the protective services since this is a test run.</returns>
        public bool Start(bool isTestRun)
        {
            try
            {
                var assembly = Assembly.GetExecutingAssembly();
                var baseDirectory = Path.GetDirectoryName(assembly.Location);
                var dllFolderName = "x64";
                var procAcrchitecture = RuntimeInformation.ProcessArchitecture;
                if(procAcrchitecture == Architecture.X86)
                {
                    dllFolderName = "x86";
                }
                else if(procAcrchitecture == Architecture.Arm64)
                {
                    dllFolderName = "arm64";
                }

                var dllDirectory = Path.Combine(baseDirectory, dllFolderName);
                SetDllDirectory(dllDirectory);

                logger = LoggerUtil.GetAppWideLogger();

                if(!isTestRun)
                {
                    try
                    { 
                        SetServicePermissions("FilterServiceProvider");
                    }
                    catch(Exception e)
                    {
                        // Must never prevent the filter from starting.
                        LoggerUtil.RecursivelyLogException(logger, e);
                    }
                }

                return provider.Start(isTestRun);
            }
            catch(Exception e)
            {
                // Critical failure.
                try
                {
                    EventLog.CreateEventSource("FilterServiceProvider", "Application");
                    EventLog.WriteEntry("FilterServiceProvider", $"Exception occurred before logger was bootstrapped: {e.ToString()}");
                }
                catch(Exception e2)
                {
                    File.AppendAllText(@"C:\FilterServiceProvider.FatalCrashLog.log", $"Fatal crash.\r\n{e.ToString()}\r\n{e2.ToString()}");
                }

                //LoggerUtil.RecursivelyLogException(logger, e);
                return false;
            }
        }


        public bool Stop()
        {
            // We always return false because we don't let anyone tell us that we're going to stop.
            return provider.Stop();
        }

        public bool Shutdown()
        {
            // Called on a shutdown event.
            return provider.Shutdown();
        }

        public void OnSessionChanged()
        {
            provider.OnSessionChanged();
        }

        #endregion Windows Service API

        /// <summary>
        /// Used to ensure clean shutdown once. 
        /// </summary>
        private Object cleanShutdownLock = new object();

        /// <summary>
        /// Logger. 
        /// </summary>
        private Logger logger;

        private ReaderWriterLockSlim appcastUpdaterLock = new ReaderWriterLockSlim();

        private TrustManager trustManager = new TrustManager();

        /// <summary>
        /// Default ctor. 
        /// </summary>
        public FilterServiceProvider()
        {
            AppDomain.CurrentDomain.UnhandledException += (sender, e) =>
            {
                if(logger != null)
                {
                    logger.Error((Exception)e.ExceptionObject);
                }
                else
                {
                    File.AppendAllText(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "FatalCrashLog.log"), $"Fatal crash. {e.ExceptionObject}");
                }
            };

            PlatformTypes.Register<IPlatformDns>((arr) => new WindowsDns());
            PlatformTypes.Register<IWifiManager>((arr) => new WindowsWifiManager());
            PlatformTypes.Register<IPlatformTrust>((arr) => new TrustManager());
            PlatformTypes.Register<ISystemServices>((arr) => new WindowsSystemServices(this));
            PlatformTypes.Register<IVersionProvider>((arr) => new VersionProvider());

            CloudVeil.Core.Windows.Platform.Init();

            provider = new CommonFilterServiceProvider(OnExtension);
        }

        const string SystemAccountIdentifier = "S-1-5-18";
        const string EveryoneIdentifier = "S-1-1-0";
        const string AdministratorsIdentifier = "S-1-5-32-544";

        private void SetDirectoryAsSystemOnly(string name)
        {
            SecurityIdentifier si = new SecurityIdentifier(SystemAccountIdentifier);
            IdentityReference userId = si.Translate(typeof(NTAccount));

            DirectorySecurity security = Directory.GetAccessControl(name);
            FileSystemAccessRule rule = new FileSystemAccessRule(userId, FileSystemRights.FullControl, InheritanceFlags.ObjectInherit, PropagationFlags.InheritOnly, AccessControlType.Allow);

            security.SetAccessRule(rule);
            security.SetAccessRuleProtection(true, false);

            Directory.SetAccessControl(name, security);
        }

        private void SetFileAsSystemOnly(string name)
        {
            SecurityIdentifier si = new SecurityIdentifier(SystemAccountIdentifier);
            IdentityReference userId = si.Translate(typeof(NTAccount));

            FileSecurity security = File.GetAccessControl(name);
            FileSystemAccessRule rule = new FileSystemAccessRule(userId, FileSystemRights.FullControl, InheritanceFlags.ObjectInherit, PropagationFlags.InheritOnly, AccessControlType.Allow);

            security.SetAccessRule(rule);
            security.SetAccessRuleProtection(true, false);
            File.SetAccessControl(name, security);
        }

        private void SetServicePermissions(string name)
        {
            SecurityIdentifier si = new SecurityIdentifier(SystemAccountIdentifier);
            SecurityIdentifier everyone = new SecurityIdentifier(EveryoneIdentifier);
            SecurityIdentifier admins = new SecurityIdentifier(AdministratorsIdentifier);


            RawSecurityDescriptor securityDescriptor = null;
            if(!Security.GetServiceSecurity(name, out securityDescriptor))
            {
                logger.Warn($"Unable to get proper service permissions for {name} because of Win32 error {Marshal.GetLastWin32Error()}");
            }
            else
            {
                while(securityDescriptor.DiscretionaryAcl.Count > 0)
                {
                    securityDescriptor.DiscretionaryAcl.RemoveAce(0);
                }

                ServiceAccessFlags systemFlags = ServiceAccessFlags.WriteOwner | ServiceAccessFlags.WriteDac | ServiceAccessFlags.ReadControl |
                    ServiceAccessFlags.Delete | ServiceAccessFlags.UserDefinedControl | ServiceAccessFlags.Interrogate | ServiceAccessFlags.PauseContinue |
                    ServiceAccessFlags.Stop | ServiceAccessFlags.Start | ServiceAccessFlags.EnumerateDependents | ServiceAccessFlags.QueryStatus |
                    ServiceAccessFlags.QueryConfig | ServiceAccessFlags.ChangeConfig;

                // Everyone, including Administrators, can only query and start the service.
                // No Stop, ChangeConfig, Delete or WriteDac: `sc config ... start= disabled`,
                // `sc failure` and `sc delete` return "Access is denied" for anyone except SYSTEM.
                ServiceAccessFlags everyoneFlags = ServiceAccessFlags.QueryConfig | ServiceAccessFlags.QueryStatus | ServiceAccessFlags.EnumerateDependents |
                ServiceAccessFlags.Start | ServiceAccessFlags.Interrogate | ServiceAccessFlags.UserDefinedControl;
                ServiceAccessFlags adminFlags = everyoneFlags | ServiceAccessFlags.ReadControl;
 
                securityDescriptor.DiscretionaryAcl.InsertAce(0, new CommonAce(AceFlags.None, AceQualifier.AccessAllowed, (int)systemFlags, si, false, null));
                securityDescriptor.DiscretionaryAcl.InsertAce(1, new CommonAce(AceFlags.None, AceQualifier.AccessAllowed, (int)adminFlags, admins, false, null));
                securityDescriptor.DiscretionaryAcl.InsertAce(2, new CommonAce(AceFlags.None, AceQualifier.AccessAllowed, (int)everyoneFlags, everyone, false, null));


                if(!Security.SetServiceSecurity(name, securityDescriptor))
                {
                    logger.Warn($"Unable to set proper service permissions for {name} because of Win32 error {Marshal.GetLastWin32Error()}");
                }
                else
                { 
                    logger.Info($"Service permissions for {name} locked down.");
                }
            }
        }

        WindowsDiverter diverter = new WindowsDiverter();
        private void OnExtension(CommonFilterServiceProvider provider)
        {
            IPCServer server = provider.IPCServer;

            IPathProvider paths = PlatformTypes.New<IPathProvider>();

            Task.Run(async () =>
            {
                ConnectivityCheck.Accessible accessible = ConnectivityCheck.Accessible.Yes;

                try
                {
                    List<ConflictReason> conflicts = ConflictDetection.SearchConflictReason();
                    server.Send<List<ConflictReason>>(IpcCall.ConflictsDetected, conflicts);

                    IFilterAgent agent = PlatformTypes.New<IFilterAgent>();

                    accessible = agent.CheckConnectivity();
                }
                catch(Exception ex)
                {
                    logger.Error(ex, "Failed to check connectivity.");
                }

                try
                {
                    diverter.UpdatePorts(AppSettings.Default.HttpsPort);
                    this.provider.OnPortsChanged += () =>
                    {
                        diverter.UpdatePorts(AppSettings.Default.HttpsPort);
                    };

                    this.provider.PolicyConfiguration.OnConfigurationLoaded += (sender, e) =>
                    {
                        FillApplicationLists();
                    };

                    WebServiceUtil.Default.AuthTokenRejected += () =>
                    {
                        diverter.Stop();
                    };

                    WebServiceUtil.Default.AuthTokenAccepted += () =>
                    {
                        logger.Info("AuthTokenAccepted");
                        if(!diverter.IsRunning)
                        {
                            StartDiverter(accessible, server);
                        }
                    };
                }
                catch(Exception ex)
                {
                    logger.Error($"Error occurred while starting the diverter.");
                    LoggerUtil.RecursivelyLogException(logger, ex);
                }

            });

        }

        private void StartDiverter(ConnectivityCheck.Accessible accessible, IPCServer server)
        {
            diverter.Start(() =>
            {
                logger.Info("Diverter was started successfully.");

                IFilterAgent agent = PlatformTypes.New<IFilterAgent>();
                ConnectivityCheck.Accessible afterDiverter = agent.CheckConnectivity();

                if(accessible == ConnectivityCheck.Accessible.Yes && afterDiverter != ConnectivityCheck.Accessible.Yes)
                {
                    server.Send<bool>(IpcCall.InternetAccessible, false);
                }
                else
                {
                    server.Send<bool>(IpcCall.InternetAccessible, true);
                }
                FillApplicationLists();
            });
        }

        private void FillApplicationLists()
        {
            if(provider == null || provider.PolicyConfiguration == null || provider.PolicyConfiguration.Configuration == null)
            {
                return;
            }

            diverter.CleanApplist();
            var allProcesess = Process.GetProcesses();
            foreach(var app in provider.PolicyConfiguration.Configuration.BlacklistedApplications)
            {
                diverter.AddBlackListedApp(app, allProcesess);
            }
            if(provider.PolicyConfiguration.Configuration.BlacklistedApplications.Count > 0)
            {
                diverter.AddBlackListedApp("CloudVeil.exe", allProcesess);//self gui app should be always filtered
            }

            foreach(var app in provider.PolicyConfiguration.Configuration.WhitelistedApplications)
            {
                diverter.AddWhiteListedApp(app, allProcesess);
            }
            diverter.AddWhiteListedApp("windows\\system32", allProcesess); //everything from that folder

            foreach(var app in provider.PolicyConfiguration.Configuration.BlockedApplications)
            {
                diverter.AddBlockedApp(app, allProcesess);
            }
            foreach(var app in provider.PolicyConfiguration.Configuration.CustomBlockedApps)
            {
                diverter.AddBlockedApp(app, allProcesess);
            }
        }
    }
}
