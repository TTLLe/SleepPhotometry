function photometry_workflow(rawFile, outDir, fs)

base = fileparts(mfilename('fullpath'));
if nargin < 1 || isempty(rawFile), rawFile = fullfile(base,'example_data','SaveData_20267231428cal_CH1.csv'); end
if nargin < 2 || isempty(outDir), outDir = fullfile(base,'output'); end
if nargin < 3 || isempty(fs), fs = 40; end
RecordingStart_s = 420;
Baseline405Window = [982.1547, 18893.994];
Baseline470Window = [982.1547, 18893.994];
ReferenceWindow = [982.1547, 18893.994];
assert(isscalar(fs) && isfinite(fs) && fs > 0 && fs == fix(fs),'Invalid sampling rate.');
if ~isfolder(outDir), mkdir(outDir); end

opts = delimitedTextImportOptions('NumVariables',6);
opts.DataLines = [2 Inf];
opts.Delimiter = ',';
opts.VariableNames = {'Channel','Time_s','Fluorescence','ManualMark','WavelengthCode','VideoMark'};
opts.VariableTypes = repmat({'double'},1,6);
opts.ExtraColumnsRule = 'ignore';
opts.EmptyLineRule = 'skip';
opts.SelectedVariableNames = {'Channel','Time_s','Fluorescence','WavelengthCode'};
A = table2array(readtable(rawFile,opts));
assert(~isempty(A) && all(isfinite(A(:))), 'Invalid input rows.');
assert(all(A(:,1)==1) && all(ismember(A(:,4),1:4)), 'Input must contain CH1 only, with valid wavelength codes.');
assert(all(A(:,2)>=0),'Timestamps must be elapsed seconds.');
for k = find(diff(A(:,2)) < 0)'
    A(k+1:end,2) = A(k+1:end,2) + (A(k,2)-A(k+1,2)+0.008);
end
t = (1:fix(max(A(:,2)))*fs)'/fs;
assert(~isempty(t),'No samples on the resampling grid.');
X = resample_wave(A,t,1);
Y = resample_wave(A,t,2);
clear A

x = baseline_correct(X,t,Baseline405Window(1),Baseline405Window(2));
y = baseline_correct(Y,t,Baseline470Window(1),Baseline470Window(2));
idx = find(t>=ReferenceWindow(1) & t<=ReferenceWindow(2));
assert(numel(idx)>2 && std(x(idx))>0,'Invalid reference fitting interval or constant reference signal.');
beta = [ones(numel(idx),1),x(idx)]\y(idx);
F = y-(beta(1)+beta(2)*x)+mean(y(idx));

assert(isscalar(RecordingStart_s) && isfinite(RecordingStart_s) && RecordingStart_s >= 0 && RecordingStart_s < t(end),'Set a valid recording start time.');
startIdx = find(t >= RecordingStart_s,1,'first');
T = table(t(startIdx:end),F(startIdx:end),'VariableNames',{'Time_s','CH1'});
writetable(T,fullfile(outDir,'Processed_Photometry.csv'));

tt = t(startIdx:end);
fig = figure('Name','CH1 (PZ) photometry correction','Color','w','NumberTitle','off','Position',[100 100 1200 430]);
plot(tt/3600,Y(startIdx:end),'Color',[.216 .435 .690],'LineWidth',.55,'DisplayName','Raw 470 nm');
hold on
plot(tt/3600,y(startIdx:end),'Color',[.898 .580 .192],'LineWidth',.55,'DisplayName','Baseline-corrected 470 nm');
plot(tt/3600,F(startIdx:end),'Color',[0 .608 .255],'LineWidth',.55,'DisplayName','405-corrected 470 nm');
hold off
xlabel('Time (h)');
ylabel('Fluorescence (a.u.)');
title('CH1 (PZ) photometry correction');
legend('Location','best','Box','off');
xlim([tt(1),tt(end)]/3600);
ax = gca;
xEnd = tt(end)/3600;
ticks = ceil(tt(1)/3600):floor(xEnd);
ticks = ticks(ticks < xEnd - 1e-9);
if ~isempty(ticks) && xEnd-ticks(end)<0.2, ticks(end)=[]; end
ax.XTick = [ticks,xEnd];
ax.XTickLabel = [arrayfun(@(v) sprintf('%g',v),ticks,'UniformOutput',false),{sprintf('%.2f',xEnd)}];
box off
set(fig,'PaperPositionMode','auto');
drawnow;
print(fig,fullfile(outDir,'CH1_Photometry_Correction.png'),'-dpng','-r300');
print(fig,fullfile(outDir,'CH1_Photometry_Correction.svg'),'-dsvg','-painters');
end

function v = resample_wave(A,t,wave)
B = A(A(:,4)==wave,2:3);
assert(size(B,1)>2,'Missing wavelength data.');
ts = spread_duplicates(B(:,1));
assert(all(diff(ts)>0),'Invalid timestamps after duplicate handling.');
v = interp1(ts,B(:,2),t,'nearest',NaN);
v(isnan(v)) = 0.1;
end

function tt = spread_duplicates(tt)
d = diff(tt)==0;
starts = find(d & [true;~d(1:end-1)]);
ends = find(d & [~d(2:end);true])+1;
for k = 1:numel(starts)
    a=starts(k); b=ends(k);
    if b<numel(tt), width=tt(b+1)-tt(b); else, width=0.02; end
    tt(a+1:b)=tt(a)+(1:b-a)'*width/(b-a+1);
end
end

function [y,a,b] = baseline_correct(x,t,from,to)
idx = find(t>=from & t<=to);
assert(numel(idx)>2 && idx(1)>1,'Baseline interval must contain at least three samples and start after the first sample.');
a=idx(1); b=idx(end);
u=(1:numel(idx))';
[p,~,mu]=polyfit(u,x(a:b),2);
r=x(a:b)-polyval(p,u,[],mu);
y=x;
y(a:b)=r+x(a-1)-r(1);
if b<numel(x), y(b+1:end)=x(b+1:end)+y(b)-x(b+1); end
end
