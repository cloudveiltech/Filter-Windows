/*
* Copyright © 2017-2018 Cloudveil Technology Inc.  
* This Source Code Form is subject to the terms of the Mozilla Public
* License, v. 2.0. If a copy of the MPL was not distributed with this
* file, You can obtain one at http://mozilla.org/MPL/2.0/.
*/using System;
using NLog;
using Win32Task = Microsoft.Win32.TaskScheduler.Task;
using Filter.Platform.Common.Util;
using Microsoft.Win32.TaskScheduler;


namespace CloudVeilService.Services
{
    internal class ServiceSpawner
    {
        private Logger logger;

        private static ServiceSpawner s_instance;

        public static ServiceSpawner Instance
        {
            get
            {
                if(s_instance == null)
                {
                    s_instance = new ServiceSpawner();
                }

                return s_instance;
            }
        }

        private const string serviceCheckTaskName = "CloudVeilCheck";

        private ServiceSpawner()
        {
            try
            {
                logger = LoggerUtil.GetAppWideLogger();
                using(TaskService service = new TaskService())
                {
                    Win32Task task = service.GetTask(serviceCheckTaskName);
                    if(task != null)
                    {
                        service.RootFolder.DeleteTask(serviceCheckTaskName);
                    }

                    TaskDefinition def = service.NewTask();
                    def.RegistrationInfo.Description = "Ensures that CloudVeil is running";
                    def.Principal.LogonType = TaskLogonType.ServiceAccount;

                    var thisAppDir = AppDomain.CurrentDomain.BaseDirectory;
                    ExecAction action = new ExecAction(string.Format("{0}{1}.exe", thisAppDir, "FilterAgent.Windows"), "start");

                    def.Actions.Add(action);

                    LogonTrigger trigger = (LogonTrigger)def.Triggers.Add(new LogonTrigger());
                    trigger.Delay = new TimeSpan(0, 2, 0);

                    service.RootFolder.RegisterTaskDefinition(serviceCheckTaskName, def);
                }
            }
            catch(Exception e)
            {
                if(logger != null)
                {
                    LoggerUtil.RecursivelyLogException(logger, e);
                }
            }
        }

        public void InitializeServices()
        {
            // Do nothing. At this point the static ctor should be
            // called and this will just ensure that.
        }
    }
}
