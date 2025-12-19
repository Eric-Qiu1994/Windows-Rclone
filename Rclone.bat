@echo off
setlocal EnableDelayedExpansion
REM 建议保存为 ANSI 编码以防止中文乱码
cd /d "%~dp0"

REM ==========================================
REM          核心路径与变量定义
REM ==========================================
set "CURRENT_DIR=%~dp0"
if "%CURRENT_DIR:~-1%"=="\" set "CURRENT_DIR=%CURRENT_DIR:~0,-1%"

set "RCLONE_EXE=%CURRENT_DIR%\rclone.exe"
set "INI_FILE=%CURRENT_DIR%\config.ini"
set "RCLONE_CONF=%CURRENT_DIR%\rclone.conf"
set "VBS_LAUNCHER=%CURRENT_DIR%\run_hidden.vbs"
set "TEMP_RUNNER=%CURRENT_DIR%\temp_mount_runner.bat"
set "TEMP_LIST=%CURRENT_DIR%\temp_remotes.txt"
set "LOG_FILE=%CURRENT_DIR%\rclone.log"
set "LNK_PATH=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\RcloneMount.lnk"

REM 检查 rclone.exe
if not exist "%RCLONE_EXE%" (
    echo [严重错误] 未找到 rclone.exe
    pause
    exit
)

REM 检查并生成默认 config.ini
if not exist "%INI_FILE%" (
    call :create_default_config
)

if "%1"=="auto_mount" goto auto_mount_logic

:menu
cls
color 0B
echo ==========================================================
echo                RCLONE 多网盘挂载管理器 Pro
echo ==========================================================
echo [配置文件]: %RCLONE_CONF%

REM --- 状态检测模块 ---
set "R_STATUS=○ Rclone 未运行"
tasklist /FI "IMAGENAME eq rclone.exe" 2>nul | find /I "rclone.exe" >nul
if not errorlevel 1 set "R_STATUS=● Rclone 正在运行"

set "S_STATUS=○ 关闭"
if exist "%LNK_PATH%" set "S_STATUS=● 开启"

echo [运行状态]: %R_STATUS%
echo [自启状态]: %S_STATUS%
echo ==========================================================
echo.
echo  1. 新建/编辑网盘配置 (rclone config)
echo  2. 挂载网盘 (选择网盘 -^> 盘符 -^> 参数)
echo  3. 停止挂载 (并重启资源管理器)
echo  4. 参数配置管理 (查看/新增参数组)
echo  5. 检查 WinFsp 环境
echo  6. 清除缓存 (Cache)
echo  7. 查看运行日志
echo  8. 手动编辑配置文件 (config.ini)
echo  9. 管理开机自启 (开启/取消)
echo  0. 退出
echo.
echo ==========================================================
set /p choice=请输入选项 (0-9): 

if "%choice%"=="1" goto run_config
if "%choice%"=="2" goto select_remote
if "%choice%"=="3" goto unmount
if "%choice%"=="4" goto manage_params
if "%choice%"=="5" goto check_env
if "%choice%"=="6" goto clearcache
if "%choice%"=="7" goto viewlog
if "%choice%"=="8" start notepad "%INI_FILE%" & goto menu
if "%choice%"=="9" goto autostart
if "%choice%"=="0" exit
goto menu

REM ==========================================
REM              逻辑功能区
REM ==========================================

:run_config
cls
echo 正在启动配置向导...
"%RCLONE_EXE%" config --config="%RCLONE_CONF%"
echo.
pause
goto menu

:read_basic_ini
REM 读取基础配置
for /f "usebackq tokens=1,* delims==" %%a in ("%INI_FILE%") do (
    set "key=%%a"
    set "val=%%b"
    set "key=!key: =!"
    if /i "!key!"=="Default_Remote" set "CFG_Default_Remote=!val!"
    if /i "!key!"=="Default_Mount" set "CFG_Default_Mount=!val!"
    if /i "!key!"=="Default_Param_Name" set "CFG_Default_Param_Name=!val!"
    if /i "!key!"=="Cache_Dir" set "CFG_Cache_Dir=!val!"
)
echo "!CFG_Cache_Dir!" | find ":" >nul
if errorlevel 1 set "CFG_Cache_Dir=%CURRENT_DIR%\!CFG_Cache_Dir!"
goto :eof

REM ==========================================
REM          步骤 1: 选择网盘
REM ==========================================
:select_remote
cls
if not exist "%RCLONE_CONF%" (
    echo [错误] 找不到 rclone.conf，请先运行选项 1。
    pause
    goto menu
)

call :read_basic_ini

REM 使用临时文件方案避免FOR循环报错
"%RCLONE_EXE%" listremotes --config="%RCLONE_CONF%" > "%TEMP_LIST%" 2>nul
for %%A in ("%TEMP_LIST%") do if %%~zA==0 (
    echo [提示] 未找到网盘配置，请先运行选项 1。
    del "%TEMP_LIST%" >nul 2>&1
    pause
    goto menu
)

set r_count=0
for /f "usebackq tokens=*" %%i in ("%TEMP_LIST%") do (
    set /a r_count+=1
    set "remote_!r_count!=%%i"
)
del "%TEMP_LIST%" >nul 2>&1

echo ==========================================
echo           1. 请选择要挂载的网盘
echo ==========================================
for /L %%i in (1,1,!r_count!) do (
    echo  %%i. !remote_%%i!
)
echo.
echo  0. 返回主菜单
echo ==========================================
set /p sel=请输入序号 (1-!r_count! 或 0): 

if "!sel!"=="" goto select_remote
if "!sel!"=="0" goto menu

if !sel! gtr !r_count! goto select_remote
if !sel! lss 1 goto select_remote

set "SELECTED_REMOTE_NAME=!remote_%sel%!"
set "SELECTED_REMOTE_NAME=!SELECTED_REMOTE_NAME::=!"

REM ==========================================
REM          步骤 2: 选择盘符
REM ==========================================
echo.
echo [当前默认盘符]: !CFG_Default_Mount!
echo (输入 0 返回主菜单)
set /p "USER_MOUNT=2. 请输入盘符 (直接回车使用默认, 或输入如 Y: ): "

if "!USER_MOUNT!"=="0" goto menu
if "!USER_MOUNT!"=="" set "USER_MOUNT=!CFG_Default_Mount!"

REM ==========================================
REM          缓存目录提示
REM ==========================================
echo.
echo -----------------------------------------------------------------
echo [重要提示] 当前缓存目录设置如下:
echo 路径: !CFG_Cache_Dir!
echo.
echo 注意: Rclone 在 full 模式下需要占用本地空间。
echo 如需修改缓存位置，请在主菜单选择 "8. 编辑 config.ini" 中的 Cache_Dir。
echo -----------------------------------------------------------------

REM ==========================================
REM          步骤 3: 选择参数
REM ==========================================
:select_param_step
echo.
echo ==========================================
echo           3. 请选择挂载参数方案
echo ==========================================

REM 解析 INI 中的 [Parameters] 区域
set "in_param_section=0"
set "p_count=0"
set "temp_param_file=%CURRENT_DIR%\temp_params.txt"

REM 将所有参数行提取到临时文件
if exist "%temp_param_file%" del "%temp_param_file%"
for /f "usebackq tokens=*" %%a in ("%INI_FILE%") do (
    set "line=%%a"
    if "!line!"=="[Parameters]" (
        set "in_param_section=1"
    ) else if "!line:~0,1!"=="[" (
        set "in_param_section=0"
    ) else if "!in_param_section!"=="1" (
        echo !line! | find "=" >nul
        if not errorlevel 1 (
            echo !line! | find ";" >nul
            if errorlevel 1 (
                echo !line! >> "%temp_param_file%"
            )
        )
    )
)

if not exist "%temp_param_file%" (
    echo [错误] config.ini 中没有找到参数配置。
    pause
    goto menu
)

REM 读取提取的参数
for /f "usebackq tokens=1,* delims==" %%a in ("%temp_param_file%") do (
    set /a p_count+=1
    set "p_name_!p_count!=%%a"
    set "p_val_!p_count!=%%b"
)
del "%temp_param_file%" >nul 2>&1

REM 显示参数列表
for /L %%i in (1,1,!p_count!) do (
    echo  %%i. !p_name_%%i!
)
echo.
echo  0. 返回主菜单
echo ==========================================
set /p p_sel=请输入序号 (1-!p_count! 或 0): 

if "!p_sel!"=="" goto select_param_step
if "!p_sel!"=="0" goto menu

if !p_sel! gtr !p_count! goto select_param_step
if !p_sel! lss 1 goto select_param_step

set "SELECTED_PARAM_VAL=!p_val_%p_sel%!"

REM 执行挂载
goto execute_mount

REM ==========================================
REM             参数管理功能
REM ==========================================
:manage_params
cls
echo ==========================================
echo             参数配置管理
echo ==========================================
echo.
echo  1. 查看当前参数列表
echo  2. 新增参数方案
echo  0. 返回主菜单
echo.
echo ==========================================
set /p mp_sel=请选择: 

if "%mp_sel%"=="1" goto view_params_only
if "%mp_sel%"=="2" goto add_new_param
if "%mp_sel%"=="0" goto menu
goto manage_params

:view_params_only
echo.
echo [config.ini 中的参数方案]
echo ------------------------------------------
set "in_sec=0"
for /f "usebackq tokens=*" %%a in ("%INI_FILE%") do (
    if "%%a"=="[Parameters]" set "in_sec=1"
    if "!in_sec!"=="1" (
        if not "%%a"=="[Parameters]" (
            if "%%a:~0,1"=="[" set "in_sec=0"
        )
        if "!in_sec!"=="1" echo %%a
    )
)
echo ------------------------------------------
echo.
pause
goto manage_params

:add_new_param
echo.
echo [新增参数方案]
set /p "new_name=请输入方案名称 (例如 ReadOnly): "
if "%new_name%"=="" goto manage_params

echo.
echo 请输入 Rclone 参数字符串 (例如 --vfs-cache-mode writes --read-only)
set /p "new_val=参数内容: "
if "%new_val%"=="" goto manage_params

REM 追加到 config.ini
echo.>> "%INI_FILE%"
echo %new_name%=%new_val%>> "%INI_FILE%"
echo.
echo [成功] 已添加方案: %new_name%
pause
goto manage_params

REM ==========================================
REM             自动挂载逻辑
REM ==========================================
:auto_mount_logic
call :read_basic_ini
if "!CFG_Default_Remote!"=="" exit

set "SELECTED_REMOTE_NAME=!CFG_Default_Remote!"
set "USER_MOUNT=!CFG_Default_Mount!"

REM 查找默认参数
set "SELECTED_PARAM_VAL="
set "target_param=!CFG_Default_Param_Name!"
set "in_p=0"

for /f "usebackq tokens=1,* delims==" %%a in ("%INI_FILE%") do (
    set "ln=%%a"
    if "!ln!"=="[Parameters]" set "in_p=1"
    if "!ln:~0,1!"=="[" if not "!ln!"=="[Parameters]" set "in_p=0"
    if "!in_p!"=="1" (
        set "k=%%a"
        set "k=!k: =!"
        if /i "!k!"=="!target_param!" set "SELECTED_PARAM_VAL=%%b"
    )
)

if "!SELECTED_PARAM_VAL!"=="" (
    set "SELECTED_PARAM_VAL=--vfs-cache-mode full --network-mode --no-console"
)

goto execute_mount

REM ==========================================
REM             执行挂载
REM ==========================================
:execute_mount
set "FINAL_REMOTE_STR=!SELECTED_REMOTE_NAME!:"
if not exist "!CFG_Cache_Dir!" mkdir "!CFG_Cache_Dir!"

echo.
echo ------------------------------------------
echo 挂载目标: !FINAL_REMOTE_STR!  --^>  !USER_MOUNT!
echo 参数方案: 使用已选配置
echo ------------------------------------------

set "FULL_CMD="%RCLONE_EXE%" mount !FINAL_REMOTE_STR! !USER_MOUNT! --config="%RCLONE_CONF%" --cache-dir "!CFG_Cache_Dir!" --log-file="%LOG_FILE%" --log-level INFO !SELECTED_PARAM_VAL!"

echo @echo off > "%TEMP_RUNNER%"
echo title Rclone Mount !SELECTED_REMOTE_NAME! >> "%TEMP_RUNNER%"
echo !FULL_CMD! >> "%TEMP_RUNNER%"

echo Dim WshShell > "%VBS_LAUNCHER%"
echo Set WshShell = CreateObject("WScript.Shell") >> "%VBS_LAUNCHER%"
echo WshShell.Run """%TEMP_RUNNER%""", 0, False >> "%VBS_LAUNCHER%"
echo Set WshShell = Nothing >> "%VBS_LAUNCHER%"

if not "%1"=="auto_mount" echo 正在后台启动...

cscript //nologo "%VBS_LAUNCHER%"

timeout /t 2 /nobreak >nul
del "%VBS_LAUNCHER%" >nul 2>&1

if "%1"=="auto_mount" exit

echo [成功] 挂载命令已发送。
echo 请检查资源管理器中 !USER_MOUNT! 是否出现。
echo.
pause
goto menu

:unmount
echo.
echo [1/3] 正在停止 Rclone 进程...
taskkill /F /IM rclone.exe >nul 2>&1

echo [2/3] 正在重启资源管理器 (清理鬼影盘符)...
taskkill /F /IM explorer.exe >nul 2>&1
timeout /t 1 /nobreak >nul
start explorer.exe

echo [3/3] 操作完成！
echo.
timeout /t 2 >nul
goto menu

:check_env
cls
echo 环境依赖检查...
set "FSP_OK=0"
if exist "C:\Program Files\WinFsp\bin\launcher-x64.exe" set "FSP_OK=1"
if "%FSP_OK%"=="0" if exist "C:\Program Files (x86)\WinFsp\bin\launcher-x86.exe" set "FSP_OK=1"

if "%FSP_OK%"=="1" (
    echo [OK] WinFsp 已安装。
) else (
    echo [NO] 未检测到 WinFsp - 挂载必需组件
    echo      下载: https://winfsp.dev/
)
pause
goto menu

:clearcache
call :read_basic_ini
tasklist /FI "IMAGENAME eq rclone.exe" 2>nul | find /I "rclone.exe" >nul
if not errorlevel 1 (
    echo [错误] Rclone 正在运行，请先停止挂载。
    pause
    goto menu
)
if exist "!CFG_Cache_Dir!" (
    echo 清除: !CFG_Cache_Dir!
    rmdir /S /Q "!CFG_Cache_Dir!"
    mkdir "!CFG_Cache_Dir!"
    echo [成功] 已重置。
)
pause
goto menu

:viewlog
cls
if exist "%LOG_FILE%" (
    powershell -Command "Get-Content '%LOG_FILE%' -Tail 20"
) else (
    echo 暂无日志。
)
echo.
pause
goto menu

:autostart
cls
REM ========================================================
REM             开机自启管理逻辑 (智能切换)
REM ========================================================
if exist "%LNK_PATH%" goto autostart_remove
goto autostart_add

:autostart_remove
echo.
echo [当前状态] ● 已开启自启
echo.
set /p d=是否取消开机自启? (y/n): 
if /i "!d!"=="y" (
    del "%LNK_PATH%"
    echo.
    echo [成功] 已取消/关闭开机自启。
)
pause
goto menu

:autostart_add
echo.
echo [当前状态] ○ 未开启自启
echo.
set /p a=是否开启开机自启? (y/n): 
if /i not "!a!"=="y" goto menu

echo 正在创建快捷方式...
set "TARGET_SCRIPT=%~f0"
set "WORK_DIR=%CURRENT_DIR%"

powershell "$s=(New-Object -COM WScript.Shell).CreateShortcut('%LNK_PATH%');$s.TargetPath='%TARGET_SCRIPT%';$s.Arguments='auto_mount';$s.WorkingDirectory='%WORK_DIR%';$s.WindowStyle=7;$s.Save()"

echo.
echo [成功] 已开启。
echo 下次开机将自动挂载 config.ini 中配置的默认网盘。
pause
goto menu

:create_default_config
(
    echo [Basic]
    echo ; 开机自启时的默认网盘
    echo Default_Remote=onedrive
    echo ; 默认挂载盘符
    echo Default_Mount=X:
    echo ; 开机自启时使用的参数方案名称 (必须在 Parameters 中存在)
    echo Default_Param_Name=Standard
    echo Cache_Dir=cache
    echo.
    echo [Parameters]
    echo ; 在这里添加多种参数方案，格式: 方案名=参数内容
    echo Standard=--vfs-cache-mode full --vfs-read-chunk-size 32M --vfs-read-chunk-size-limit 1G --vfs-cache-max-age 24h --vfs-cache-max-size 10G --buffer-size 64M --network-mode --volname "MyDrive" --no-console
    echo Minimal=--vfs-cache-mode writes --network-mode --no-console
    echo ReadOnly=--vfs-cache-mode full --read-only --network-mode --no-console
) > "%INI_FILE%"
echo [初始化] config.ini 已生成。
goto :eof
