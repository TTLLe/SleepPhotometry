function R = sleep_photometry_workflow
root = fileparts(mfilename('fullpath'));
out = fullfile(root,'output');
if ~exist(out,'dir'), mkdir(out); end
P = readtable(fullfile(root,'example_data','photometry','Processed_Photometry.csv'));
assert(isequal(P.Properties.VariableNames,{'Time_s','CH1'}),'Expected Time_s and CH1 columns.');
assert(all(isfinite(P.Time_s)) && all(diff(P.Time_s)>0),'Invalid photometry timestamps.');
T = readtable(fullfile(root,'example_data','TTL_Pairs.csv'));
C = readcell(fullfile(root,'example_data','sleep','Sleep_Scoring_4019.xlsx'),'Sheet','epoch');
idx = str2double(string(C(2:end,1)));
valid = isfinite(idx);
states = string(C(2:end,2)); states = states(valid);
idx = idx(valid); idx = idx(:); states = states(:);
assert(isequal(idx(:),(0:numel(idx)-1)'), 'Epoch indices must be consecutive and zero-based.');
assert(all(ismember(states,["W","NR","R"])), 'Unknown sleep state.');
epochSec = 4;
sleepStart = 0.453989;
duration = numel(idx)*epochSec;
pTTL = T.PhotometryTime_s;
eTTL = T.SleepDeviceTime_s;
assert(height(T)==4 && all(isfinite(pTTL)) && all(isfinite(eTTL)) && ...
    all(diff(pTTL)>0) && all(diff(eTTL)>0),'Invalid paired TTL timestamps.');
guard = .25*min([diff(pTTL);diff(eTTL)]);
assert(max(abs(diff(pTTL)-diff(eTTL)))<guard,'TTL interval mismatch; inspect pairing.');
a = (eTTL(end)-eTTL(1))/(pTTL(end)-pTTL(1));
b = eTTL(1)-a*pTTL(1);
map = @(x) eTTL(1)+a*(double(x)-pTTL(1));
correctedTTL = map(pTTL);
correctedTTL([1 end]) = eTTL([1 end]);
T.Residual_ms = 1000*(correctedTTL-eTTL);
T.Role = ["Anchor";"Validation";"Validation";"Anchor"];
writetable(T,fullfile(out,'ttl_alignment.csv'));
r = T.Residual_ms(2:end-1);
rmse = sqrt(mean(r.^2)); maxerr = max(abs(r));
tlog = map(P.Time_s);
t = tlog-sleepStart;
keep = t>=0 & t<duration;
t = t(keep);
ep = floor(t/epochSec);
state = states(ep+1);
Y = P.CH1(keep);
assert(all(isfinite(Y)),'Invalid CH1 fluorescence.');
A = table(P.Time_s(keep),tlog(keep),t,ep,state,Y,'VariableNames', ...
    {'PhotometryTime_s','SleepLogTime_s','SleepTime_s','EpochIndex','SleepState','CH1'});
writetable(A,fullfile(out,'Aligned_Photometry_Sleep.csv'));

f = figure('Color','w','Position',[100 100 1400 355]);
x0=.077; width=.825; xEnd=duration/3600;
ax=axes('Parent',f,'Position',[x0 .745 width .16]); hold(ax,'on');
stateNames=["W","NR","R"]; labels={'Wake','NREM','REM'};
colors=[1 .827 .149; .141 .600 .949; .710 .600 .961];
edges=[1;find(states(2:end)~=states(1:end-1))+1;numel(states)+1];
for j=1:numel(edges)-1
    i=find(stateNames==states(edges(j)),1);
    yy=3-i; xx=(edges(j)-1)*epochSec/3600;
    w=(edges(j+1)-edges(j))*epochSec/3600;
    patch(ax,[xx xx+w xx+w xx],[yy-.5 yy-.5 yy+.5 yy+.5],colors(i,:),'EdgeColor','none');
end
xlim(ax,[0 xEnd]); ylim(ax,[-.5 2.5]); axis(ax,'off');
for j=1:3
    text(ax,xEnd*1.018,3-j,labels{j},'Clipping','off','FontSize',11);
end
text(ax,-xEnd*.065,1,'State','Rotation',90,'HorizontalAlignment','center','VerticalAlignment','middle','Clipping','off','FontSize',11);

ax=axes('Parent',f,'Position',[x0 .195 width .49]); hold(ax,'on');
plot(ax,t/3600,Y,'Color',[0 .608 .255],'LineWidth',.48);
lo=floor(min(Y))-.5; hi=ceil(max(Y))+.5;
barStart=median(Y)-2.5;
lo=min(lo,barStart-.5); hi=max(hi,barStart+5.5);
xlim(ax,[0 xEnd]); ylim(ax,[lo hi]);
ax.YTick=[]; ax.YColor='none'; ax.Box='off'; ax.FontSize=10;
ticks=0:floor(xEnd);
ticks=ticks(ticks < xEnd-1e-9);
if ~isempty(ticks) && xEnd-ticks(end)<.08, ticks(end)=[]; end
xticks(ax,[ticks xEnd]);
xticklabels(ax,[arrayfun(@(v) sprintf('%g',v),ticks,'UniformOutput',false),{sprintf('%.2f',xEnd)}]);
xlabel(ax,'Time from scored recording start (h)','FontSize',11);
text(ax,-xEnd*.065,(lo+hi)/2,'Fluorescence (a.u.)','Rotation',90,'HorizontalAlignment','center','VerticalAlignment','middle','Clipping','off','FontSize',11);
text(ax,xEnd*1.018,barStart+2.5,'PZ','Clipping','off','FontSize',11);
barx=xEnd*1.057;
plot(ax,[barx barx],[barStart barStart+5],'k','LineWidth',1.15,'Clipping','off');
text(ax,xEnd*1.07,barStart+2.5,'5','Clipping','off','FontSize',11);
set(f,'PaperPositionMode','auto');
drawnow;
print(f,fullfile(out,'PZ_Sleep_Photometry_Alignment.png'),'-dpng','-r300');
print(f,fullfile(out,'PZ_Sleep_Photometry_Alignment.svg'),'-dsvg','-painters');
g=figure('Color','w','Position',[100 100 1100 340]); ax=axes(g,'Position',[.03 .08 .94 .86]); axis(ax,[0 1 0 1]); axis(ax,'off'); hold(ax,'on');
text(ax,.01,.95,'TTL alignment | Mouse 4019','FontSize',16,'FontWeight','bold');
x=[.02 .27 .58 .89]; headers={'TTL','Photometry time (s)','Sleep device time (s)','Residual (ms)'};
for j=1:4, text(ax,x(j),.78,headers{j},'FontWeight','bold','HorizontalAlignment','center'); end
for j=1:height(T)
    yy=.63-(j-1)*.135;
    plot(ax,[.01 .99],[yy+.08 yy+.08],'Color',[.84 .86 .88]);
    if j==1 || j==height(T), residual='0 (anchor)'; else, residual=sprintf('%+.2f',T.Residual_ms(j)); end
    v={sprintf('%d',T.TTL(j)),sprintf('%.3f',T.PhotometryTime_s(j)),sprintf('%.6f',T.SleepDeviceTime_s(j)),residual};
    for k=1:4, text(ax,x(k),yy,v{k},'HorizontalAlignment','center'); end
end
text(ax,.01,.025,sprintf('Independent validation: RMSE = %.2f ms; max |residual| = %.2f ms.',rmse,maxerr),'FontSize',10);
set(g,'PaperPositionMode','auto');
print(g,fullfile(out,'TTL_Alignment_Table.png'),'-dpng','-r300');
print(g,fullfile(out,'TTL_Alignment_Table.svg'),'-dsvg','-painters');
R=struct('Slope',a,'Offset_s',b,'RMSE_ms',rmse,'MaxResidual_ms',maxerr,'AlignedSamples',height(A),'Duration_s',duration);
end
