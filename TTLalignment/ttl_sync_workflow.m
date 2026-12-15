function R = ttl_sync_workflow(mode,cfg)

if nargin<1 || isempty(mode), mode="raw"; end
if nargin<2 || isempty(cfg), cfg=struct(); end
mode=lower(string(mode));
assert(isscalar(mode) && mode=="raw", ...
    'Use raw for offline analysis. For TTL generation, run ttl_random_5h_gui.');
assert(isstruct(cfg) && isscalar(cfg),'cfg must be a scalar struct.');
R=[];


base=string(fileparts(mfilename('fullpath')));
example=fullfile(base,"example_data");

defaults=struct( ...
    'photoFile',fullfile(example,"photometry","SaveData_20261211357event.csv"), ...
    'eegFile',fullfile(example,"sleep","13_55_22_119.txt"), ...
    'commandFile',fullfile(example,"ftdi","TTL_5h_20261201_135753_tp4e4e324b_88d7_4b33_a67c_57e5d072aee9.txt"), ...
    'expectedCount',100, ...
    'eventCode',"1", ...
    'photoTimeFactor',1, ...
    'eegTimeFactor',1, ...
    'diChannel',1, ...
    'requireOtherDILow',true, ...
    'intervalGuardFraction',0.25, ...
    'outputDir',fullfile(base,"output"), ...
    'showFigure',true);

fields=fieldnames(cfg);
for j=1:numel(fields)
    assert(isfield(defaults,fields{j}),'Unknown option: %s',fields{j});
    defaults.(fields{j})=cfg.(fields{j});
end
cfg=defaults;
validateattributes(cfg.expectedCount,{'numeric'},{'scalar','integer','>=',2});
validateattributes(cfg.diChannel,{'numeric'},{'scalar','integer','>=',1,'<=',6});
validateattributes(cfg.intervalGuardFraction,{'numeric'},{'scalar','>',0,'<',0.5});
validateattributes(cfg.photoTimeFactor,{'numeric'},{'scalar','finite','positive'});
validateattributes(cfg.eegTimeFactor,{'numeric'},{'scalar','finite','positive'});

[e,eegAudit]=readEEGEvents(cfg.eegFile,cfg.eventCode,cfg.eegTimeFactor);
command=[];
if strlength(string(cfg.commandFile))>0
    command=readCommandLog(cfg.commandFile);
end

[p,photoAudit]=extractPhotoEvents(cfg.photoFile,cfg);

p=p(:); e=e(:);
pairAudit=checkPairs(p,e,command,cfg);
n=numel(p); id=(1:n)';
anchor=(id==1 | id==n); heldOut=~anchor;


firstError=1000*(e(1)+(p-p(1))-e);


k=(e(end)-e(1))/(p(end)-p(1));
offset=e(1)-k*p(1);
map=@(t) e(1)+k*(double(t)-p(1));
corrected=map(p);
corrected(anchor)=e(anchor);
error_ms=1000*(corrected-e);


stats=errorMetrics(error_ms(heldOut));
points=table(id,e,p,corrected,error_ms,'VariableNames', ...
    {'ttl_id','sleep_time_s','photometry_raw_time_s', ...
     'photometry_corrected_time_s','error_ms'});

if ~isfolder(cfg.outputDir), mkdir(cfg.outputDir); end
csvPath=fullfile(cfg.outputDir,"ttl_alignment.csv");
pngPath=fullfile(cfg.outputDir,"ttl_alignment.png");
svgPath=fullfile(cfg.outputDir,"ttl_alignment.svg");

writetable(points,csvPath);
plotValidationAB(p,e,error_ms,stats,cfg,pngPath,svgPath);

ftdiResult=[];
if ~isempty(command)
    ftdiResult=exportFTDIValidation(p,e,command,pairAudit,cfg);
end

R=struct('mode',mode,'points',points,'nPaired',n, ...
    'offset_s',offset,'scale',k,'photoAnchor_s',p([1 end]), ...
    'eegAnchor_s',e([1 end]),'mapPhotometryTime',map, ...
    'heldOut',stats,'pairing',pairAudit,'photoAudit',photoAudit, ...
    'eegAudit',eegAudit,'firstMarkerFinalError_ms',firstError(end), ...
    'csvPath',csvPath,'pngPath',pngPath,'svgPath',svgPath, ...
    'ftdi',ftdiResult);

fprintf('\nPaired TTLs: %d\n',n);
fprintf('Maximum native/EEG interval difference: %.3f ms\n', ...
    pairAudit.nativeVsEEG_maxIntervalDifference_ms);
fprintf('Mapping: EEG seconds = %.12f + %.15f * photometry seconds\n', ...
    offset,k);
fprintf('Final error after first-marker-only alignment: %+.3f ms\n', ...
    firstError(end));
if stats.n>0
    fprintf('Held-out TTLs: %d | RMSE %.6f ms | P95 %.6f ms | Max abs %.6f ms\n', ...
        stats.n,stats.rms_ms,stats.p95_abs_ms,stats.max_abs_ms);
else
    fprintf('Only two fitted anchors; no independent validation events.\n');
end
fprintf('CSV: %s\nPNG: %s\nSVG: %s\n',char(csvPath),char(pngPath),char(svgPath));
end

function writeTxt(path,content,mode)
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


function requireFile(path)
assert(isfile(path),'Required input not found: %s',char(path));
end

function [tRise,audit]=extractPhotoEvents(path,cfg)

requireFile(path);
X=readmatrix(path,'FileType','text','Delimiter',',','NumHeaderLines',1);
assert(size(X,2)>=7,'Expected native CSV with at least seven columns.');
di=X(:,1:6); t=X(:,7)*cfg.photoTimeFactor;
clear X
assert(numel(t)>=2 && all(isfinite(t)) && all(diff(t)>=0), ...
    'Invalid or decreasing native sample timestamps.');
assert(all(di(:)==0 | di(:)==1),'Digital inputs must contain binary 0/1 values.');
if cfg.requireOtherDILow
    other=di(:,setdiff(1:6,cfg.diChannel));
    assert(~any(other(:)),'Unexpected activity on other DI channels.');
end

high=(di(:,cfg.diChannel)==1);
edge=diff(double(high));
rise=find(edge==1)+1;
fall=find(edge==-1)+1;
assert(~high(1) && ~high(end) && ~isempty(rise) && ...
    numel(rise)==numel(fall) && all(rise<fall), ...
    'Incomplete HIGH run or missing TTL rising edges.');
tRise=t(rise);
assert(all(diff(tRise)>0),'Native TTL onset timestamps must increase.');
dt=diff(t);
audit=struct('source',string(path),'rawEdgeExtractionPerformed',true, ...
    'nSamples',numel(t),'nRises',numel(rise), ...
    'first_s',t(1),'last_s',t(end),'repeatedTimestampSteps',nnz(dt==0), ...
    'medianStep_ms',1000*median(dt),'largestStep_ms',1000*max(dt), ...
    'minHighSamples',min(fall-rise),'maxHighSamples',max(fall-rise));
end

function [e,audit] = readEEGEvents(path,eventCode,factor)

requireFile(path);
lines = strip(readlines(path)); lines(lines=="")=[];
times = nan(numel(lines),1); codes = strings(numel(lines),1);
for j=1:numel(lines)
    tok = regexp(char(lines(j)),'^\s*(\S+)\s+(\S+)\s*$','tokens','once');
    assert(~isempty(tok),'Malformed EEG event log line %d.',j);
    times(j)=str2double(tok{1})*factor; codes(j)=string(tok{2});
end
assert(all(isfinite(times)) && all(diff(times)>=0), ...
    'EEG event timestamps must be finite and chronological.');
start = times(codes=="R-Start"); stop = times(codes=="R-End");
assert(numel(start)==1 && numel(stop)==1 && start<stop, ...
    'Expected one EEG recording start and one recording end.');
e = times(codes==string(eventCode));
assert(~isempty(e) && all(e>=start & e<=stop) && all(diff(e)>0), ...
    'Selected EEG TTL events are absent, out of order or outside recording.');
audit = struct('source',string(path),'eventCode',string(eventCode), ...
    'recordingStart_s',start,'recordingEnd_s',stop,'nRises',numel(e));
end

function command = readCommandLog(path)

requireFile(path);
lines = readlines(path);
plan = zeros(0,2); attempt = zeros(0,1); ok = zeros(0,3);
summary = struct(); target_ms=NaN;
for j=1:numel(lines)
    s = split(lines(j),char(9));
    if isempty(s), continue; end
    switch s(1)
        case "# TargetHigh_ms"
            target_ms=str2double(s(2));
        case "PLAN"
            assert(numel(s)>=4,'Malformed PLAN line.');
            plan(end+1,:)=[str2double(s(2)),str2double(s(3))]; 
        case "ATTEMPT"
            assert(numel(s)>=4,'Malformed ATTEMPT line.');
            attempt(end+1,1)=str2double(s(2)); 
        case "PULSE_OK"
            assert(numel(s)>=11,'Malformed PULSE_OK line.');
           
            ok(end+1,:)=[str2double(s(2)),str2double(s(3)),str2double(s(5))]; 
        case "SUMMARY"
            assert(numel(s)>=3,'Malformed SUMMARY line.');
            key=char(s(2)); summary.(key)=s(3);
    end
end
need={'Status','PlannedCount','CompletedCommandCycles','Elapsed_s','FinalLOWCommandReturned'};
assert(all(isfield(summary,need)),'Incomplete command log summary.');
n = str2double(summary.PlannedCount);
assert(isfinite(n) && n>=2 && n==floor(n),'Invalid planned count.');
ids=(1:n)';
assert(summary.Status=="COMPLETED" && ...
    str2double(summary.CompletedCommandCycles)==n && ...
    str2double(summary.FinalLOWCommandReturned)==1 && ...
    isequal(plan(:,1),ids) && isequal(attempt,ids) && isequal(ok(:,1),ids), ...
    'FTDI run incomplete or command IDs out of order.');
assert(all(isfinite(plan(:))) && all(isfinite(ok(:))) && ...
    isequal(plan(:,2),ok(:,2)) && all(diff(plan(:,2))>0) && all(diff(ok(:,3))>0), ...
    'FTDI schedule or return timestamps are inconsistent.');
assert(isfinite(target_ms) && target_ms>0 && ...
    isfinite(str2double(summary.Elapsed_s)) && str2double(summary.Elapsed_s)>0, ...
    'Invalid command-log duration or target width.');
command = struct('source',string(path),'planned_s',plan(:,2), ...
    'highReturn_s',ok(:,3),'targetHigh_ms',target_ms, ...
    'elapsed_s',str2double(summary.Elapsed_s),'status',summary.Status);
end


function audit=checkPairs(p,e,command,cfg)
n=cfg.expectedCount;
assert(numel(p)==n && numel(e)==n, ...
    'Expected %d TTLs, got native=%d and EEG=%d. Inspect missing/extra markers.', ...
    n,numel(p),numel(e));
series={p(:),e(:)}; names=["photo_native","eeg_emg"];
if ~isempty(command)
    assert(numel(command.highReturn_s)==n,'FTDI command count mismatch.');
    series{end+1}=command.highReturn_s(:);
    names(end+1)="command";
end
minGap=inf;
for j=1:numel(series)
    t=series{j};
    assert(all(isfinite(t)) && all(diff(t)>0), ...
        'Nonfinite or nonincreasing timestamps in %s.',char(names(j)));
    minGap=min(minGap,min(diff(t)));
end
audit=struct('minGap_s',minGap,'guard_s',cfg.intervalGuardFraction*minGap, ...
    'nativeVsEEG_maxIntervalDifference_ms',1000*max(abs(diff(p)-diff(e))));
checks=[1 2];
if ~isempty(command), checks=[checks;1 3;2 3]; end
for j=1:size(checks,1)
    a=checks(j,1); b=checks(j,2);
    delta=max(abs(diff(series{a})-diff(series{b})));
    audit.(char(names(a)+"_vs_"+names(b)+"_ms"))=1000*delta;
    assert(delta<audit.guard_s, ...
        'Interval mismatch: %s vs %s; inspect pairing.',char(names(a)),char(names(b)));
end
end

function s=errorMetrics(err)

err=err(:); err=err(isfinite(err)); n=numel(err);
s=struct('n',n,'rms_ms',NaN,'median_abs_ms',NaN,'p95_abs_ms',NaN, ...
    'max_abs_ms',NaN,'min_signed_ms',NaN,'max_signed_ms',NaN);
if n==0, return; end
mag=sort(abs(err)); q=1+(n-1)*0.95; lo=floor(q); hi=ceil(q);
s.rms_ms=sqrt(mean(err.^2));
s.median_abs_ms=median(mag);
s.p95_abs_ms=mag(lo)+(q-lo)*(mag(hi)-mag(lo));
s.max_abs_ms=mag(end);
s.min_signed_ms=min(err); s.max_signed_ms=max(err);
end



function plotValidationAB(p,e,err,stats,cfg,pngPath,svgPath)

x=(p-p(1))/3600; z=(e-e(1))/3600; n=numel(x);
teal=[0 0.50 0.47]; slate=[0.44 0.50 0.58];
bg=[1 1 1];
vis='off'; if cfg.showFigure, vis='on'; end
fig=figure('Visible',vis,'Color',bg,'InvertHardcopy','off', ...
    'Units','centimeters','Position',[3 3 17.6 12], ...
    'Name','TTL synchronization validation');
tl=tiledlayout(fig,2,1,'Padding','compact','TileSpacing','loose');

axA=nexttile(tl,1);
set(axA,'Color',bg);
plot(axA,reshape([x';x';nan(1,n)],[],1), ...
    reshape([0.70;1.30;NaN]*ones(1,n),[],1), ...
    'Color',teal,'LineWidth',0.7);
hold(axA,'on');
plot(axA,reshape([z';z';nan(1,n)],[],1), ...
    reshape([-0.30;0.30;NaN]*ones(1,n),[],1), ...
    'Color',slate,'LineWidth',0.7);
set(axA,'YTick',[0 1],'YTickLabel',{'EEG/EMG','Photometry DI1'});
ylim(axA,[-0.55 1.55]);
title(axA,sprintf('A   Shared TTL markers (%d per system)',n), ...
    'FontWeight','bold','Interpreter','none');

axB=nexttile(tl,2);
set(axB,'Color',bg);
scatter(axB,x,err,17,'MarkerEdgeColor',teal, ...
    'MarkerFaceColor','w','LineWidth',0.8);
if stats.n>0
    title(axB,sprintf('B   Two-point alignment | n = %d held out | RMSE = %.2f ms', ...
        stats.n,stats.rms_ms),'FontWeight','bold','Interpreter','none');
else
    title(axB,'B   Two fitted anchors; no held-out events', ...
        'FontWeight','bold','Interpreter','none');
end
ylabel(axB,'Timing error (ms)');
xlabel(axB,'Elapsed time since the first TTL (h)');
ylim(axB,[min(-14.5,min(err)-2),max(16.5,max(err)+2)]);

last=max([x;z]); margin=max(last*0.016,1e-5);
for ax=[axA axB]
    xlim(ax,[-margin,last+margin]);
    set(ax,'Color',bg,'XColor',[0 0 0],'YColor',[0 0 0], ...
        'FontName','Arial','FontSize',9,'Box','off','TickDir','out', ...
        'LineWidth',0.7,'XGrid','off','YGrid','off', ...
        'XMinorGrid','off','YMinorGrid','off');
end
linkaxes([axA axB],'x');
for ax=[axA axB]
    set([ax.Title ax.XLabel ax.YLabel],'Color',[0 0 0]);
end
drawnow;

exportgraphics(fig,pngPath,'Resolution',300,'BackgroundColor',bg);
exportgraphics(fig,svgPath,'ContentType','vector','BackgroundColor',bg);
if ~cfg.showFigure, close(fig); end
end


function result=exportFTDIValidation(p,e,command,pairAudit,cfg)

f=command.highReturn_s(:);
n=numel(p); id=(1:n)';
anchor=(id==1 | id==n);
held=~anchor;
gp=[NaN;diff(p)]; ge=[NaN;diff(e)]; gf=[NaN;diff(f)];
dpf=1000*(gp-gf);
def=1000*(ge-gf);
dpe=1000*(gp-ge);
kp=(f(end)-f(1))/(p(end)-p(1));
ke=(f(end)-f(1))/(e(end)-e(1));
ap=f(1)-kp*p(1);
ae=f(1)-ke*e(1);
pf=f(1)+kp*(p-p(1));
ef=f(1)+ke*(e-e(1));
pf(anchor)=f(anchor); ef(anchor)=f(anchor);
rpf=1000*(pf-f); ref=1000*(ef-f);
sp=errorMetrics(rpf(held)); se=errorMetrics(ref(held));
T=table(id,f,p,e,gf,gp,ge,dpf,def,dpe,pf,ef,rpf,ref, ...
    'VariableNames',{'ttl_id','ftdi_high_return_s','photometry_raw_time_s', ...
    'sleep_time_s','ftdi_interval_s','photometry_interval_s','eeg_emg_interval_s', ...
    'photometry_minus_ftdi_interval_ms','eeg_emg_minus_ftdi_interval_ms', ...
    'photometry_minus_eeg_interval_ms','photometry_on_ftdi_time_s', ...
    'eeg_emg_on_ftdi_time_s','photometry_minus_ftdi_error_ms', ...
    'eeg_emg_minus_ftdi_error_ms'});
csvPath=fullfile(cfg.outputDir,"ttl_ftdi_validation.csv");
jsonPath=fullfile(cfg.outputDir,"ttl_ftdi_summary.json");
writetable(T,csvPath);

summary=struct();
summary.reference="FTDI PULSE_OK HIGH software-command return time";
summary.limitation="Software timing reference only; not measured electrical TTL edges.";
summary.counts=struct('photometry',n,'eeg_emg',numel(e),'ftdi',numel(f));
summary.ftdi_status=command.status;
summary.pairing_guard_ms=1000*pairAudit.guard_s;
summary.raw_inter_pulse_interval_difference=struct( ...
    'photometry_minus_eeg_emg',compactMetrics(dpe(2:end)), ...
    'photometry_minus_ftdi',compactMetrics(dpf(2:end)), ...
    'eeg_emg_minus_ftdi',compactMetrics(def(2:end)));
summary.two_anchor_held_out_residual=struct( ...
    'photometry_minus_ftdi',compactMetrics(rpf(held)), ...
    'eeg_emg_minus_ftdi',compactMetrics(ref(held)));
summary.two_anchor_held_out_residual.photometry_minus_ftdi.mapping= ...
    struct('scale',kp,'offset_s',ap);
summary.two_anchor_held_out_residual.eeg_emg_minus_ftdi.mapping= ...
    struct('scale',ke,'offset_s',ae);
writeTxt(jsonPath,[jsonencode(summary,'PrettyPrint',true) newline],'w');
result=struct('points',T,'summary',summary,'csvPath',csvPath, ...
    'jsonPath',jsonPath);
fprintf('\nSupplementary FTDI software-clock verification:\n');
fprintf('  Event counts (photometry / EEG-EMG / FTDI): %d / %d / %d\n',n,numel(e),numel(f));
fprintf('  Max raw interval differences P-E / P-F / E-F: %.3f / %.3f / %.3f ms\n', ...
    max(abs(dpe(2:end))),max(abs(dpf(2:end))),max(abs(def(2:end))));
if sp.n>0
    fprintf('  P-FTDI held-out RMSE: %.6f ms\n',sp.rms_ms);
    fprintf('  E-FTDI held-out RMSE: %.6f ms\n',se.rms_ms);
end
fprintf('  CSV: %s\n  JSON: %s\n',char(csvPath),char(jsonPath));
end

function m=compactMetrics(x)
s=errorMetrics(x);
m=struct('n',s.n,'rmse_ms',s.rms_ms, ...
    'p95_abs_ms',s.p95_abs_ms,'max_abs_ms',s.max_abs_ms);
end
