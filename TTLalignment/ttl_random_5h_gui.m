function ttl_random_5h_gui

port = [];
running = false;
closing = false;
stopRequested = false;
ready = false;
N = 100;
duration = 5*60*60;
minGap = 5;               % minimum planned gap and initial/final margin (s)
width = 0.020;
lateTolerance = 2.5;     % do not issue a stale marker after a long stall
runLog = '';
runClock = [];
startUTC = [];
planned = [];
completed = 0;
attempted = 0;
currentPulse = 0;
phase = 'IDLE';
outcome = 'NOT_STARTED';
detail = '';
highTimes = nan(N,1);

fig = figure('Name','Random TTL - 5 hour experiment', ...
    'NumberTitle','off','MenuBar','none','ToolBar','none', ...
    'Resize','off','Position',[300 250 560 490], ...
    'Color',[0.96 0.97 0.98], ...
    'CloseRequestFcn',@onClose);
movegui(fig,'center');

uicontrol(fig,'Style','text','String','Random TTL - 5 hours', ...
    'Position',[22 440 516 32],'FontSize',17,'FontWeight','bold', ...
    'HorizontalAlignment','left','BackgroundColor',get(fig,'Color'));
uicontrol(fig,'Style','text','String','100 random pulses  |  5 hours  |  20 ms HIGH target', ...
    'Position',[22 410 516 24],'FontSize',11, ...
    'HorizontalAlignment','left','BackgroundColor',get(fig,'Color'));

uicontrol(fig,'Style','text','String','COM port:', ...
    'Position',[22 366 80 25],'HorizontalAlignment','left', ...
    'FontSize',11,'BackgroundColor',get(fig,'Color'));
portEdit = uicontrol(fig,'Style','edit','String','COM3', ...
    'Position',[102 368 94 28],'FontSize',11,'Callback',@onPortChange);
connectBtn = uicontrol(fig,'Style','pushbutton','String','Connect / Retry', ...
    'Position',[207 368 152 28],'FontSize',10,'Callback',@onConnect);
serialStatus = uicontrol(fig,'Style','text','String','Not connected', ...
    'Position',[22 333 516 27],'FontSize',11, ...
    'HorizontalAlignment','left','BackgroundColor',get(fig,'Color'));

countText = uicontrol(fig,'Style','text','String','0 / 100', ...
    'Position',[22 276 516 50],'FontSize',30,'FontWeight','bold', ...
    'BackgroundColor',get(fig,'Color'));
timeText = uicontrol(fig,'Style','text','String','Ready to connect', ...
    'Position',[22 246 516 24],'FontSize',11, ...
    'BackgroundColor',get(fig,'Color'));
startBtn = uicontrol(fig,'Style','pushbutton','String','START', ...
    'Position',[22 198 350 40],'FontSize',15,'FontWeight','bold', ...
    'BackgroundColor',[0.78 0.90 0.81],'Enable','off','Callback',@onStart);
stopBtn = uicontrol(fig,'Style','pushbutton','String','STOP', ...
    'Position',[386 198 152 40],'FontSize',13, ...
    'Enable','off','Callback',@onStop);

logBox = uicontrol(fig,'Style','listbox','String',{'Waiting for serial connection.'}, ...
    'Position',[22 54 516 111],'FontSize',9,'FontName','FixedWidth', ...
    'Max',1,'Min',0);
fileText = uicontrol(fig,'Style','text','String','TXT: created when START is clicked', ...
    'Position',[22 171 516 22],'FontSize',9,'HorizontalAlignment','left', ...
    'BackgroundColor',get(fig,'Color'));
uicontrol(fig,'Style','text', ...
    'String','Software command status only. Verify physical TTL on a scope.', ...
    'Position',[22 10 516 24],'FontSize',9,'HorizontalAlignment','left', ...
    'BackgroundColor',get(fig,'Color'));


drawnow;
onConnect([],[]);

    function appendLog(msg)
        if ~isgraphics(fig), return; end
        rows = get(logBox,'String');
        if ischar(rows), rows = cellstr(rows); end
        rows{end+1,1} = char(msg);
        if numel(rows)>100, rows = rows(end-99:end); end
        set(logBox,'String',rows,'Value',numel(rows));
        fprintf('%s\n',char(msg));
    end

    function status(msg,good)
        if good, c = [0.08 0.42 0.20]; else, c = [0.70 0.20 0.14]; end
        set(serialStatus,'String',msg,'ForegroundColor',c);
    end

    function updateControls()
        if ~isgraphics(fig), return; end
        if running
            set(startBtn,'Enable','off');
            set(stopBtn,'Enable','on');
            set(portEdit,'Enable','off');
            set(connectBtn,'Enable','off');
        else
            set(stopBtn,'Enable','off');
            set(portEdit,'Enable','on');
            set(connectBtn,'Enable','on');
            if ready
                set(startBtn,'Enable','on');
            else
                set(startBtn,'Enable','off');
            end
        end
    end

    function onPortChange(~,~)
        if running || closing, return; end
        if ~ready, return; end
        if ~strcmpi(strtrim(get(portEdit,'String')),char(port.Port))
            disconnectPort();
            status('Port changed. Click Connect / Retry.',false);
            updateControls();
        end
    end

    function onConnect(~,~)
        if running || closing, return; end
        disconnectPort();
        updateControls();
        name = upper(strtrim(get(portEdit,'String')));
        set(portEdit,'String',name);
        try
            assert(~isempty(regexp(name,'^COM[0-9]+$','once')), ...
                'Enter a valid COM port, e.g. COM3.');
            allPorts = string(serialportlist('all'));
            freePorts = string(serialportlist('available'));
            appendLog(sprintf('All ports: %s',char(strjoin(allPorts,', '))));
            assert(any(strcmpi(allPorts,name)), ...
                '%s not found. Check USB/FTDI driver.',name);
            assert(any(strcmpi(freePorts,name)), ...
                '%s busy/unavailable. Close the original GUI.',name);
            port = serialport(name,9600);
            port.FlowControl = 'none';
            setRTS(port,false);
            ready = true;
            status(sprintf('%s connected | 9600 | LOW requested',name),true);
            set(timeText,'String','Ready. Click START.');
            appendLog(sprintf('[PORT_OPEN_OK] %s; RTS LOW command returned.',name));
        catch ME
            disconnectPort();
            status('Connection failed - see log',false);
            set(timeText,'String','Check COM port and retry.');
            appendLog(['[PORT_ERROR] ' ME.message]);
        end
        updateControls();
    end


    function onStart(~,~)
        if running || closing || ~ready, return; end
        if ~strcmpi(strtrim(get(portEdit,'String')),char(port.Port))
            onPortChange([],[]);
            return;
        end

        runLog = '';
        runClock = [];
        startUTC = [];
        planned = [];
        completed = 0;
        attempted = 0;
        currentPulse = 0;
        highTimes = nan(N,1);
        phase = 'INITIALIZE';
        outcome = 'INTERRUPTED';
        detail = 'Run interrupted before normal completion.';
        running = true;
        stopRequested = false;
        guard = onCleanup(@finishRun);
        updateControls();
        set(countText,'String',sprintf('0 / %d',N));
        set(timeText,'String','Preparing random schedule and TXT...');
        set(fileText,'String','TXT: preparing...','TooltipString','');
        try
            assert(strcmp(pause('query'),'on'), ...
                'MATLAB pause is disabled. Enable pause before starting.');
            setRTS(port,false);
            assert(duration > (N+1)*minGap && minGap > width + lateTolerance, ...
                'Invalid duration / minimum gap / pulse width configuration.');

            % Uniformly distributed ordered random points, conditional on
            % the minimum gap and margins. No fixed per-hour pulse count.
            phase = 'MAKE_SCHEDULE';
            seed = mod(floor(posixtime(datetime('now','TimeZone','UTC'))*1000),2^32);
            stream = RandStream('mt19937ar','Seed',seed);
            freeSpan = duration - (N+1)*minGap;
            planned = sort(rand(stream,N,1))*freeSpan + (1:N)'*minGap;
            assert(numel(planned)==N && all(diff(planned)>=minGap-1e-8) && ...
                planned(1)>=minGap && planned(end)<=duration-minGap+1e-8, ...
                'Generated schedule failed its constraints.');

            % Save the full schedule BEFORE starting any pulse.
            phase = 'CREATE_TXT';
            folder = pwd;
            [~,uniqueSuffix] = fileparts(tempname(folder));
            stamp = datestr(now,'yyyymmdd_HHMMSS');
            filename = sprintf('TTL_5h_%s_%s.txt',stamp,uniqueSuffix);
            runLog = fullfile(folder,filename);
            planHeader = sprintf([ ...
                '# Random TTL experiment\n' ...
                '# Format: tab-separated records, mixed record types\n' ...
                '# Port\t%s\n# BaudRate\t9600\n' ...
                '# PlannedDuration_s\t%.3f\n# PlannedPulseCount\t%d\n' ...
                '# TargetHigh_ms\t%.3f\n# MinimumPlannedGap_s\t%.3f\n' ...
                '# InitialAndFinalMargin_s\t%.3f\n# LateAbortThreshold_s\t%.3f\n' ...
                '# RandomMethod\tUniform ordered points conditional on minimum gap\n' ...
                '# RandomSeed\t%.0f\n' ...
                '# Electrical edges and pulse widths are NOT measured by software.\n' ...
                '# Elapsed times use tic/toc; UTC estimates use start UTC + elapsed.\n' ...
                '# PLAN\tPulse\tScheduledElapsed_s\tPlannedGapFromPrevious_s\n'], ...
                char(port.Port),duration,N,1000*width,minGap,minGap,lateTolerance,seed);
            planText = '';
            for j = 1:N
                if j==1, gap=NaN; else, gap=planned(j)-planned(j-1); end
                planText = [planText sprintf('PLAN\t%d\t%.6f\t%.6f\n', ...
                    j,planned(j),gap)]; %#ok<AGROW>
            end
            writeTxt(runLog,[planHeader planText], 'w');
            set(fileText,'String',['TXT: ' filename],'TooltipString',runLog);
            appendLog(['[LOG] ' runLog]);
            appendLog('[PLAN] Full random schedule saved. 100 pulses planned.');

            % Experiment begins here, after successful creation of the TXT.
            phase = 'START_CLOCK';
            startUTC = datetime('now','TimeZone','UTC');
            runClock = tic;
            writeTxt(runLog,sprintf([ ...
                'RUN_START\t%s\n' ...
                '# ATTEMPT\tPulse\tScheduledElapsed_s\tBeforeCommandLogElapsed_s\n' ...
                '# PULSE_OK\tPulse\tScheduledElapsed_s\tHighRequestElapsed_s\tHighReturnElapsed_s\tLowReturnElapsed_s\tScheduleError_ms\tHighCall_ms\tSoftwareHold_ms\tActualCommandInterval_s\tHighReturnUTC_estimated\n'], ...
                utcString(startUTC)), 'a');
            appendLog('[START] 5-hour experiment started.');

            for k = 1:N
                currentPulse = k;
                phase = 'WAIT_FOR_PULSE';
                target = planned(k);
                % Also respect the preceding software HIGH-return time.
                due = target;
                if k>1, due=max(due,highTimes(k-1)+minGap); end
                waitFor(due,k);
                if stopRequested, break; end

                phase = 'DEADLINE_CHECK';
                if toc(runClock)-target > lateTolerance || toc(runClock)>=duration-width
                    error('TTL:MissedDeadline', ...
                        'Pulse %d missed its deadline. No catch-up burst sent.',k);
                end

                % Record an attempt before touching RTS. If interrupted
                % mid-command, ATTEMPT without PULSE_OK means uncertain.
                phase = 'LOG_ATTEMPT';
                writeTxt(runLog,sprintf('ATTEMPT\t%d\t%.6f\t%.6f\n', ...
                    k,target,toc(runClock)), 'a');
                attempted = k;
                if toc(runClock)-target > lateTolerance || toc(runClock)>=duration-width
                    error('TTL:MissedDeadline','Pulse %d became stale before HIGH.',k);
                end

                % Retain the hardware-tested LOW -> HIGH -> 20ms -> LOW sequence.
                % Do not pump GUI callbacks or write files while HIGH.
                phase = 'PRE_LOW';
                setRTS(port,false);
                if toc(runClock)-target > lateTolerance || toc(runClock)>=duration-width
                    error('TTL:MissedDeadline','Pulse %d became stale after PRE_LOW.',k);
                end
                phase = 'HIGH';
                highRequest = toc(runClock);
                setRTS(port,true);
                highTimes(k) = toc(runClock);
                phase = 'HOLD';
                holdClock = tic;
                while toc(holdClock)<width
                    % Same short busy wait as the verified 5-pulse GUI.
                end
                phase = 'LOW';
                setRTS(port,false);
                lowReturn = toc(runClock);
                completed = k;

                if k==1, delta=NaN; else, delta=highTimes(k)-highTimes(k-1); end
                delayMs = 1000*(highTimes(k)-target);
                highCallMs = 1000*(highTimes(k)-highRequest);
                softwareHoldMs = 1000*(lowReturn-highTimes(k));
                phase = 'LOG_RESULT';
                writeTxt(runLog,sprintf([ ...
                    'PULSE_OK\t%d\t%.6f\t%.6f\t%.6f\t%.6f\t%.3f\t%.3f\t%.3f\t%.6f\t%s\n'], ...
                    k,target,highRequest,highTimes(k),lowReturn,delayMs,highCallMs, ...
                    softwareHoldMs,delta,utcString(startUTC+seconds(highTimes(k)))), 'a');
                set(countText,'String',sprintf('%d / %d',completed,N));
                appendLog(sprintf('[TTL %03d/%d] t=%.3fs; dt=%.3fs; err=%.1fms', ...
                    k,N,highTimes(k),delta,delayMs));
                drawnow;
                if stopRequested, break; end
            end

            if completed==N && ~stopRequested
                % Continue until the full 5 hours have elapsed.
                phase = 'WAIT_FOR_END';
                currentPulse = 0;
                appendLog('[ALL_TTL_SENT] Waiting for the 5-hour end time.');
                waitFor(duration,0);
            end
            if stopRequested
                outcome = 'STOPPED';
                detail = 'Operator requested stop or window close.';
            elseif completed==N && toc(runClock)>=duration
                outcome = 'COMPLETED';
                detail = 'Full session elapsed; all pulse command cycles completed.';
            else
                outcome = 'INCOMPLETE';
                detail = 'Session ended without fulfilling all completion conditions.';
            end
        catch ME
            outcome = 'ERROR';
            detail = sprintf('%s | %s | %s',phase,ME.identifier,ME.message);
            ready = false;
            status('Run error - reconnect to retry',false);
            appendLog(['[ERROR] ' detail]);
        end
        clear guard;
    end

    function waitFor(target,k)
        while ~stopRequested
            elapsed = toc(runClock);
            remaining = target-elapsed;
            if remaining<=0, break; end
            sessionRemaining = max(0,duration-elapsed);
            if k>0
                msg = sprintf('Next TTL %d in %s | session left %s', ...
                    k,clockText(remaining),clockText(sessionRemaining));
            else
                msg = sprintf('100 / 100 sent | session left %s', ...
                    clockText(sessionRemaining));
            end
            set(timeText,'String',msg);
            drawnow limitrate;
            if stopRequested, break; end
            pause(min(0.10,max(0,target-toc(runClock))));
        end
    end

    function onStop(~,~)
        if running
            stopRequested = true;
            set(stopBtn,'Enable','off');
            set(timeText,'String','Stopping...');
        end
    end

    function ok = requestLow()
        ok = false;
        if isempty(port), return; end
        try
            if isvalid(port)
                setRTS(port,false);
                ok = true;
            else
                ready = false;
            end
        catch ME
            ready = false;
            if isgraphics(fig)
                status('LOW command failed - check hardware',false);
                appendLog(['[LOW_ERROR] ' ME.message]);
            end
        end
    end

    function finishRun()
        % Preserve original cleanup behavior; record outcomes after LOW.
        lowOK = requestLow();
        if ~lowOK
            ready = false;
            if strcmp(outcome,'COMPLETED'), outcome='ERROR'; end
            detail = [detail ' Final LOW command not confirmed.'];
        end
        if isempty(runClock), elapsed=NaN; else, elapsed=toc(runClock); end
        endUTC = utcString(datetime('now','TimeZone','UTC'));
        if completed>=2
            meanGap=mean(diff(highTimes(1:completed)));
            observedMinGap=min(diff(highTimes(1:completed)));
        else
            meanGap=NaN;
            observedMinGap=NaN;
        end
        if completed>0 && numel(planned)>=completed
            maxError=max(abs(highTimes(1:completed)-planned(1:completed)))*1000;
        else
            maxError=NaN;
        end
        detail = regexprep(detail,'[\r\n\t]+',' ');
        saved = false;
        if ~isempty(runLog)
            try
                summary = sprintf([ ...
                    '\nSUMMARY\tStatus\t%s\n' ...
                    'SUMMARY\tEndUTC\t%s\n' ...
                    'SUMMARY\tElapsed_s\t%.6f\n' ...
                    'SUMMARY\tPlannedCount\t%d\n' ...
                    'SUMMARY\tAttemptCount\t%d\n' ...
                    'SUMMARY\tCompletedCommandCycles\t%d\n' ...
                    'SUMMARY\tRemainingCommandCycles\t%d\n' ...
                    'SUMMARY\tMeanCommandInterval_s\t%.6f\n' ...
                    'SUMMARY\tMinCommandInterval_s\t%.6f\n' ...
                    'SUMMARY\tMaxAbsScheduleError_ms\t%.3f\n' ...
                    'SUMMARY\tFinalLOWCommandReturned\t%d\n' ...
                    'SUMMARY\tLastPulseIndex\t%d\n' ...
                    'SUMMARY\tLastPhase\t%s\n' ...
                    'SUMMARY\tDetail\t%s\n'], ...
                    outcome,endUTC,elapsed,N,attempted,completed,N-completed, ...
                    meanGap,observedMinGap,maxError,lowOK,currentPulse,phase,detail);
                writeTxt(runLog,summary,'a');
                saved = true;
                appendLog(['[TXT_SAVED] ' runLog]);
            catch ME
                ready = false;
                appendLog(['[LOG_ERROR] Final TXT write failed: ' ME.message]);
            end
        end
        if isgraphics(fig)
            if saved
                set(timeText,'String',sprintf('%s - %d / %d | TXT saved', ...
                    outcome,completed,N));
            else
                set(timeText,'String',sprintf('%s - %d / %d | TXT NOT finalized', ...
                    outcome,completed,N));
            end
            appendLog(sprintf('[%s] %d / %d software command cycles.', ...
                outcome,completed,N));
        end
        running = false;
        if ~ready, disconnectPort(); end
        if closing
            disconnectPort();
            if isgraphics(fig), delete(fig); end
        else
            updateControls();
        end
    end

    function disconnectPort()
        requestLow();
        ready = false;
        if ~isempty(port)
            try
                if isvalid(port), delete(port); end
            catch ME
                if isgraphics(fig), appendLog(['[RELEASE_ERROR] ' ME.message]); end
            end
        end
        port = [];
    end

    function onClose(~,~)
        closing = true;
        if running
            stopRequested = true;
            set(fig,'Visible','off');
        else
            disconnectPort();
            delete(fig);
        end
    end
end


function out = clockText(s)
s = max(0,ceil(s));
out = sprintf('%02d:%02d:%02d',floor(s/3600),floor(mod(s,3600)/60),mod(s,60));
end

function out = utcString(t)
t.TimeZone = 'UTC';
t.Format = 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z''';
out = char(t);
end

function writeTxt(path,content,mode)
% Opening and closing for every record flushes the MATLAB file buffer.
% OS caching/power loss can still prevent durable storage.
[fid,msg] = fopen(path,mode,'n','UTF-8');
if fid<0, error('TTL:LogOpen','Cannot open TXT: %s',msg); end
try
    n = fprintf(fid,'%s',content);
    [msg,err] = ferror(fid);
    if n<0 || err~=0
        error('TTL:LogWrite','Cannot write TXT: %s',msg);
    end
catch ME
    fclose(fid);
    rethrow(ME);
end
if fclose(fid)~=0
    error('TTL:LogClose','Could not close/flush TXT: %s',path);
end
end
