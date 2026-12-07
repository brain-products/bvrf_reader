function hdrFile = bvrf_generate(outDir, baseName, varargin)
% bvrf_generate() - Write a synthetic BrainVision Recording Format (BVRF)
%                   file set that follows the BVRF 1.0.0 specification.
%
% Usage:
%   >> hdrFile = bvrf_generate(outDir, baseName);
%   >> hdrFile = bvrf_generate(outDir, baseName, 'key', value, ...);
%
% Inputs:
%   outDir   - Output folder (created if it does not exist).
%   baseName - Base file name without extension. The files written are
%              <baseName>.bvrh (header), .bvrd (data), .bvrm (markers) and,
%              optionally, .bvri (impedances).
%
% Optional 'key', value pairs:
%   'numChannels'      - EEG channels per participant. (Default: 8)
%   'numParticipants'  - Number of participants. With more than one, a
%                        Participants section is written and every channel,
%                        electrode, reference and ground carries a
%                        ParticipantId (P1, P2, ...). (Default: 1)
%   'srate'            - Sampling frequency in Hz. (Default: 500)
%   'duration'         - Recording length in seconds. (Default: 10)
%   'numericDataType'  - 'Int16', 'Int32', 'Single' or 'Double'.
%                        (Default: 'Int16')
%   'amplitude'        - Sine amplitude in microvolts. (Default: 50)
%   'resolutionPerBit' - Microvolts per stored unit. Written to the header
%                        only when it is not 1. (Default: 0.1 for integer
%                        types, 1 for floating-point types)
%   'channelNames'     - 1 x numChannels cell array of channel names, used
%                        for every participant. (Default: Ch1..ChN)
%   'reference'        - Name of the reference electrode. '' writes no
%                        reference (no References section and no
%                        Composition.Minus). (Default: 'Ref')
%   'markerInterval'   - Seconds between Stimulus markers. 0 writes only the
%                        start and end markers. (Default: 1)
%   'flagImpedances'   - true/false. Write the impedance file. (Default: true)
%   'taskName'         - Task.Name. '' writes no Task section. (Default: '')
%
% Outputs:
%   hdrFile - Full path of the written header file (.bvrh).
%
% Signal:
%   File channel k (counted over all participants, in header order) holds
%   amplitude * sin(2*pi*f_k*t), with f_k = 1 + 2*(k-1) Hz (1, 3, 5, ... Hz).
%   The highest frequency must stay below srate/2.
%
% Example:
%   >> f = bvrf_generate(tempdir, 'demo', 'numChannels', 4, 'srate', 250);
%   >> [~, ALLEEG] = eeg_loadbvrf(tempdir, 'demo.bvrh');
%
% Author: Ramon Martinez-Cancino, Brain Products GmbH, 2025
%
% Copyright (C) 2025 Brain Products GmbH
%
% Permission is hereby granted, free of charge, to any person obtaining a copy
% of this software and associated documentation files (the "Software"), to deal
% in the Software without restriction, including without limitation the rights
% to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
% copies of the Software, and to permit persons to whom the Software is
% furnished to do so, subject to the following conditions:
%
% The above copyright notice and this permission notice shall be included in all
% copies or substantial portions of the Software.
%
% THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
% IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
% FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
% AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
% LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
% OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
% SOFTWARE.

hdrFile = [];
if nargin < 2
    help bvrf_generate;
    return;
end

%% ---------------------------------------------------------------------
%   Parse inputs
% ----------------------------------------------------------------------
opt = struct;
try
    for i = 1:2:numel(varargin)
        opt.(varargin{i}) = varargin{i+1};
    end
catch
    error('bvrf_generate:Options', 'bvrf_generate: calling convention {''key'', value, ... } error');
end

try opt.numChannels;      catch, opt.numChannels      = 8;       end
try opt.numParticipants;  catch, opt.numParticipants  = 1;       end
try opt.srate;            catch, opt.srate            = 500;     end
try opt.duration;         catch, opt.duration         = 10;      end
try opt.numericDataType;  catch, opt.numericDataType  = 'Int16'; end
try opt.amplitude;        catch, opt.amplitude        = 50;      end
try opt.resolutionPerBit; catch, opt.resolutionPerBit = [];      end
try opt.channelNames;     catch, opt.channelNames     = {};      end
try opt.reference;        catch, opt.reference        = 'Ref';   end
try opt.markerInterval;   catch, opt.markerInterval   = 1;       end
try opt.flagImpedances;   catch, opt.flagImpedances   = true;    end
try opt.taskName;         catch, opt.taskName         = '';      end

opt = checkOptions(opt);
outDir   = char(outDir);
baseName = char(baseName);
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

nChanTotal = opt.numChannels * opt.numParticipants;
nSamples   = round(opt.duration * opt.srate);
freqs      = 1 + 2 * (0:nChanTotal-1);
if freqs(end) >= opt.srate / 2
    error('bvrf_generate:Nyquist', ...
        ['bvrf_generate: the highest channel frequency (%g Hz) must be below half the ' ...
         'sampling rate (%g Hz). Use fewer channels or a higher sampling rate.'], ...
        freqs(end), opt.srate / 2);
end
if nSamples < 1
    error('bvrf_generate:Duration', 'bvrf_generate: duration must give at least one sample.');
end

%% ---------------------------------------------------------------------
%   Data (.bvrd): multiplexed (sample-major), little-endian
% ----------------------------------------------------------------------
t      = (0:nSamples-1) / opt.srate;
signal = opt.amplitude * sin(2 * pi * freqs(:) * t);   % [channels x samples], uV
raw    = signal / opt.resolutionPerBit;
precision = lower(opt.numericDataType);
if any(strcmp(precision, {'int16', 'int32'}))
    raw = round(raw);
    lim = double(intmax(precision));
    if max(abs(raw(:))) > lim
        error('bvrf_generate:Range', ...
            ['bvrf_generate: amplitude / resolutionPerBit = %g does not fit in %s (max %d). ' ...
             'Lower the amplitude or raise resolutionPerBit.'], ...
            max(abs(raw(:))), opt.numericDataType, lim);
    end
end
fid = fopen(fullfile(outDir, [baseName '.bvrd']), 'w', 'ieee-le');
if fid < 0
    error('bvrf_generate:Write', 'bvrf_generate: cannot write to %s.', outDir);
end
fwrite(fid, raw(:), precision);
fclose(fid);

%% ---------------------------------------------------------------------
%   Header (.bvrh)
% ----------------------------------------------------------------------
hdr = buildHeader(opt);
txt = jsonencode(hdr, 'PrettyPrint', true);
% MATLAB field names cannot start with '$'
txt = regexprep(txt, '"x_schema"', '"$schema"', 'once');
hdrFile = fullfile(outDir, [baseName '.bvrh']);
writeUtf8Bom(hdrFile, txt);

%% ---------------------------------------------------------------------
%   Markers (.bvrm) and impedances (.bvri)
% ----------------------------------------------------------------------
startTime = datetime('now', 'TimeZone', 'local');
writeUtf8Bom(fullfile(outDir, [baseName '.bvrm']), buildMarkers(opt, nSamples, startTime));
if opt.flagImpedances
    writeUtf8Bom(fullfile(outDir, [baseName '.bvri']), buildImpedances(opt, startTime));
end
end

%% =====================================================================
%   Helper: checkOptions
% =====================================================================
function opt = checkOptions(opt)
isPosInt = @(x) isnumeric(x) && isscalar(x) && x >= 1 && x == round(x);
isPos    = @(x) isnumeric(x) && isscalar(x) && x > 0;

if ~isPosInt(opt.numChannels),     error('bvrf_generate:Options', 'bvrf_generate: numChannels must be a positive integer.'); end
if ~isPosInt(opt.numParticipants), error('bvrf_generate:Options', 'bvrf_generate: numParticipants must be a positive integer.'); end
if ~isPos(opt.srate),              error('bvrf_generate:Options', 'bvrf_generate: srate must be a positive number.'); end
if ~isPos(opt.duration),           error('bvrf_generate:Options', 'bvrf_generate: duration must be a positive number.'); end
if ~isPos(opt.amplitude),          error('bvrf_generate:Options', 'bvrf_generate: amplitude must be a positive number.'); end
if ~isnumeric(opt.markerInterval) || ~isscalar(opt.markerInterval) || opt.markerInterval < 0
    error('bvrf_generate:Options', 'bvrf_generate: markerInterval must be a number >= 0.');
end

types = {'Int16', 'Int32', 'Single', 'Double'};
idx = find(strcmpi(types, char(opt.numericDataType)), 1);
if isempty(idx)
    error('bvrf_generate:NumericDataType', 'bvrf_generate: numericDataType must be one of: %s.', strjoin(types, ', '));
end
opt.numericDataType = types{idx};   % exact casing required by the spec

if isempty(opt.resolutionPerBit)
    if idx <= 2
        opt.resolutionPerBit = 0.1;
    else
        opt.resolutionPerBit = 1;
    end
elseif ~isPos(opt.resolutionPerBit)
    error('bvrf_generate:Options', 'bvrf_generate: resolutionPerBit must be a positive number.');
end

opt.reference      = strtrim(char(opt.reference));
opt.taskName       = strtrim(char(opt.taskName));
opt.flagImpedances = logical(opt.flagImpedances);

if isempty(opt.channelNames)
    opt.channelNames = arrayfun(@(k) sprintf('Ch%d', k), 1:opt.numChannels, 'UniformOutput', false);
else
    opt.channelNames = strtrim(cellstr(opt.channelNames));
    opt.channelNames = opt.channelNames(:)';
    if numel(opt.channelNames) ~= opt.numChannels
        error('bvrf_generate:ChannelNames', 'bvrf_generate: channelNames must have numChannels (%d) names.', opt.numChannels);
    end
end
allNames = electrodeNames(opt);
if numel(unique(allNames)) ~= numel(allNames) || any(cellfun('isempty', allNames))
    error('bvrf_generate:ChannelNames', ...
        'bvrf_generate: channel names must be non-empty, unique and different from ''Gnd'' and the reference name.');
end
if opt.flagImpedances && ~all(cellfun(@isvarname, allNames))
    error('bvrf_generate:ChannelNames', ...
        ['bvrf_generate: with impedances, electrode names must be valid MATLAB identifiers ' ...
         '(the reader turns impedance columns into struct fields).']);
end
end

%% =====================================================================
%   Helper: electrodeNames (channels, then reference, then ground)
% =====================================================================
function names = electrodeNames(opt)
if isempty(opt.reference)
    names = [opt.channelNames, {'Gnd'}];
else
    names = [opt.channelNames, {opt.reference, 'Gnd'}];
end
end

%% =====================================================================
%   Helper: buildHeader
% =====================================================================
function hdr = buildHeader(opt)
multi  = opt.numParticipants > 1;
nPart  = opt.numParticipants;
nChan  = opt.numChannels;
pids   = arrayfun(@(k) sprintf('P%d', k), 1:nPart, 'UniformOutput', false);
elList = electrodeNames(opt);
hasRef = ~isempty(opt.reference);

hdr = struct();
hdr.x_schema       = 'https://www.brainproducts.com/schemas/json/BVRF/BVRFHeader-1.0.0.json';
hdr.BVRF           = struct('Version', '1.0.0');
hdr.BVRFHeaderFile = struct('Version', '1.0.0');
if ~isempty(opt.taskName)
    hdr.Task = struct('Name', opt.taskName);
end
if multi
    % Arrays are stored as cell arrays so that jsonencode always writes JSON
    % arrays, even with a single element.
    hdr.Participants = cellfun(@(id) struct('Id', id), pids, 'UniformOutput', false);
end
hdr.RecordingSoftware = struct('Name', 'bvrf_generate', 'Version', '1.0.0');

eegMod = struct();
eegMod.BVRFFiles.DataFile   = struct('Version', '1.0.0', 'NumericDataType', opt.numericDataType);
eegMod.BVRFFiles.MarkerFile = struct('Version', '1.0.0');
if opt.flagImpedances
    eegMod.BVRFFiles.ImpedanceFile = struct('Version', '1.0.0');
end
eegMod.DataSpecific = struct('SamplingFrequencyInHertz', opt.srate);

electrodes = cell(1, nPart * numel(elList));
references = cell(1, nPart * hasRef);
grounds    = cell(1, nPart);
channels   = cell(1, nPart * nChan);
for p = 1:nPart
    for e = 1:numel(elList)
        electrodes{(p-1)*numel(elList) + e} = withParticipant(struct('Name', elList{e}), multi, pids{p});
    end
    if hasRef
        references{p} = withParticipant(struct('Name', opt.reference, ...
            'Composition', {{struct('Name', opt.reference)}}), multi, pids{p});
    end
    grounds{p} = withParticipant(struct('Name', 'Gnd', ...
        'Composition', {{struct('Name', 'Gnd')}}), multi, pids{p});

    for k = 1:nChan
        ch = struct();
        ch.Name = opt.channelNames{k};
        ch.Type = 'EEG';
        ch.Unit = [char(181) 'V'];   % "µV" (micro sign, written as UTF-8)
        ch.Composition = struct('Plus', struct('Name', opt.channelNames{k}));
        if hasRef
            ch.Composition.Minus = struct('Name', opt.reference, 'Section', 'References');
        end
        if opt.resolutionPerBit ~= 1
            ch.ResolutionPerBit = opt.resolutionPerBit;
        end
        channels{(p-1)*nChan + k} = withParticipant(ch, multi, pids{p});
    end
end
eegMod.Electrodes = electrodes;
if hasRef
    eegMod.References = references;
end
eegMod.Grounds  = grounds;
eegMod.Channels = channels;
hdr.EEGModality = eegMod;
end

function s = withParticipant(s, multi, pid)
% Put ParticipantId first. With a single participant it must not appear.
if multi
    names = ['ParticipantId'; fieldnames(s)];
    s.ParticipantId = pid;
    s = orderfields(s, names);
end
end

%% =====================================================================
%   Helper: buildMarkers
% =====================================================================
function txt = buildMarkers(opt, nSamples, startTime)
multi = opt.numParticipants > 1;
tab   = sprintf('\t');
if multi
    cols = {'Sample', 'Type', 'Code', 'Value', 'ParticipantId', 'Channel', 'DateTime', 'StartEndId', 'Comment'};
else
    % ParticipantId column omitted with a single participant
    cols = {'Sample', 'Type', 'Code', 'Value', 'Channel', 'DateTime', 'StartEndId', 'Comment'};
end

if opt.markerInterval > 0
    step = round(opt.markerInterval * opt.srate);
    stim = step:step:nSamples-1;
else
    stim = [];
end
guid = makeGuid();

% Columns of each row: Sample, Type, Code, Value, StartEndId, Comment
rows = cell(numel(stim) + 2, 6);
rows(1, :) = {0, 'Recording Info', 'Saving', '', guid, 'Start of recording'};
for k = 1:numel(stim)
    rows(k+1, :) = {stim(k), 'Stimulus', 'S', '1', '', ''};
end
rows(end, :) = {nSamples-1, 'Recording Info', 'Saving', '', guid, 'End of recording'};

lines = cell(1, size(rows, 1) + 1);
lines{1} = strjoin(cols, tab);
for r = 1:size(rows, 1)
    sample = rows{r, 1};
    dt = isoTime(startTime + seconds(sample / opt.srate));
    if multi
        vals = {sprintf('%d', sample), rows{r, 2:4}, '', '', dt, rows{r, 5:6}};  % empty ParticipantId = all participants
    else
        vals = {sprintf('%d', sample), rows{r, 2:4}, '', dt, rows{r, 5:6}};
    end
    lines{r+1} = strjoin(vals, tab);
end
txt = [strjoin(lines, newline) newline];
end

%% =====================================================================
%   Helper: buildImpedances
% =====================================================================
function txt = buildImpedances(opt, startTime)
tab    = sprintf('\t');
elList = electrodeNames(opt);
nEl    = numel(elList);
nPart  = opt.numParticipants;

pidRow = cell(1, nEl * nPart);
elRow  = cell(1, nEl * nPart);
valRow = cell(1, nEl * nPart);
for p = 1:nPart
    for e = 1:nEl
        c = (p-1)*nEl + e;
        pidRow{c} = sprintf('P%d', p);
        elRow{c}  = elList{e};
        valRow{c} = sprintf('%.1f', 1 + 19 * rand);   % 1-20 kOhm
    end
end

lines = {};
if nPart > 1
    lines{end+1} = strjoin(['ParticipantId', pidRow], tab);
end
lines{end+1} = strjoin(['Electrode', elRow], tab);
lines{end+1} = ['Impedance Measurement [k' char(937) ']'];        % kΩ
lines{end+1} = strjoin([isoTime(startTime - seconds(60)), valRow], tab);  % one minute before recording
txt = [strjoin(lines, newline) newline];
end

%% =====================================================================
%   Generic helpers
% =====================================================================
function writeUtf8Bom(file, txt)
% The spec requires UTF-8 with BOM for the header, marker and impedance files.
fid = fopen(file, 'w');
if fid < 0
    error('bvrf_generate:Write', 'bvrf_generate: cannot write %s.', file);
end
fwrite(fid, [uint8([239 187 191]), unicode2native(txt, 'UTF-8')], 'uint8');
fclose(fid);
end

function s = isoTime(dt)
dt.Format = 'yyyy-MM-dd''T''HH:mm:ss.SSSSSSxxx';
s = char(dt);
end

function g = makeGuid()
try
    g = char(java.util.UUID.randomUUID().toString());
catch
    h = lower(dec2hex(randi([0 15], 1, 32), 1))';
    g = sprintf('%s-%s-%s-%s-%s', h(1:8), h(9:12), h(13:16), h(17:20), h(21:32));
end
g = ['{' g '}'];
end
