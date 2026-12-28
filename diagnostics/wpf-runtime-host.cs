/* Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
 * Runs a .NET 10 program with the desktop runtime that Altium 26 installs. Arguments: PROGRAM.dll ... */
using System;using System.Runtime.InteropServices;class H{
[DllImport("kernel32",CharSet=CharSet.Unicode)]static extern IntPtr LoadLibraryW(string p);
[DllImport("hostfxr.dll",CharSet=CharSet.Unicode,CallingConvention=CallingConvention.Cdecl)]static extern int hostfxr_main_startupinfo(int n,string[] a,string h,string r,string app);
static int Main(string[] a){string r=@"C:\Program Files\Altium\AD26\System\DotNet\Runtime";LoadLibraryW(r+@"\host\fxr\10.0.10\hostfxr.dll");var v=new string[a.Length];a.CopyTo(v,0);v[0]="host.exe";return hostfxr_main_startupinfo(v.Length,v,r+@"\dotnet.exe",r,a[0]);}}
