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
                    def.Principal.UserId = "SYSTEM";
                    def.Principal.RunLevel = TaskRunLevel.Highest;
                    def.Settings.DisallowStartIfOnBatteries = false;
                    def.Settings.StopIfGoingOnBatteries = false;
                    def.Settings.MultipleInstances = TaskInstancesPolicy.IgnoreNew;
                    def.Settings.ExecutionTimeLimit = TimeSpan.FromMinutes(5);
                    def.Settings.StartWhenAvailable = true;


                    var thisAppDir = AppDomain.CurrentDomain.BaseDirectory;
                    ExecAction action = new ExecAction(string.Format("{0}{1}.exe", thisAppDir, "FilterAgent.Windows"), "start");

                    def.Actions.Add(action);

                    LogonTrigger trigger = (LogonTrigger)def.Triggers.Add(new LogonTrigger());
                    trigger.Delay = new TimeSpan(0, 2, 0);

                    def.Triggers.Add(new BootTrigger { Delay = TimeSpan.FromMinutes(1) });
                    def.Triggers.Add(new TimeTrigger(DateTime.Now)
                    {
                        Repetition = new RepetitionPattern(TimeSpan.FromMinutes(10), TimeSpan.Zero)
                    });
                    service.RootFolder.RegisterTaskDefinition(serviceCheckTaskName, def,
                        TaskCreation.CreateOrUpdate, "SYSTEM", null, TaskLogonType.ServiceAccount);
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

        public static void RemoveServiceCheckTask()
        {
            var log = LoggerUtil.GetAppWideLogger();
            try
            {
                using(TaskService service = new TaskService())
                {
                    if(service.GetTask(serviceCheckTaskName) != null)
                    {
                        service.RootFolder.DeleteTask(serviceCheckTaskName);
                        log.Info("CloudVeilCheck task removed after authorized deactivation.");
                    }
                }
            }
            catch(Exception e)
            {
                LoggerUtil.RecursivelyLogException(log, e);
            }
        }
    }
}
