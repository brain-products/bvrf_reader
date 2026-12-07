classdef tBvrfGenerate < matlab.unittest.TestCase
    % Round-trip tests: files written by bvrf_generate must load through
    % eeg_loadbvrf, loadbvrf and pop_loadbvrf with the expected content.

    properties
        Dir   % temporary folder for the current test
    end

    properties (TestParameter)
        precision = {'Int16', 'Int32', 'Single', 'Double'};
    end

    methods (TestClassSetup)
        function setupPath(testCase)
            bvrftest.addPaths(testCase);
        end
    end

    methods (TestMethodSetup)
        function makeTempFolder(testCase)
            f = testCase.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            testCase.Dir = f.Folder;
        end
    end

    methods (Test)
        function sinesRoundTripAllPrecisions(testCase, precision)
            srate = 200; nChan = 4; amp = 50;
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', nChan, ...
                'srate', srate, 'duration', 2, 'numericDataType', precision, ...
                'amplitude', amp);
            [hdr, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh');

            testCase.verifyEqual(hdr.EEGModality.BVRFFiles.DataFile.NumericDataType, precision);
            testCase.verifyNumElements(A, 1);
            EEG = A{1};
            testCase.verifyEqual(EEG.nbchan, nChan);
            testCase.verifyEqual(EEG.pnts, 2 * srate);
            testCase.verifyEqual(EEG.srate, srate);
            testCase.verifyEqual({EEG.chanlocs.labels}, {'Ch1', 'Ch2', 'Ch3', 'Ch4'});
            testCase.verifyEqual(EEG.ref, 'Ref');

            t = (0:EEG.pnts-1) / srate;
            expected = amp * sin(2 * pi * (1 + 2 * (0:nChan-1))' * t);
            rpb = safe_get(hdr.EEGModality.Channels(1), 'ResolutionPerBit', 1);
            testCase.verifyEqual(EEG.data, expected, 'AbsTol', rpb / 2 + 1e-4);
        end

        function headerFollowsSpec(testCase)
            f = bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'taskName', 'Demo');
            fid = fopen(f, 'r');
            bytes = fread(fid, Inf, '*uint8')';
            fclose(fid);
            testCase.verifyEqual(bytes(1:3), uint8([239 187 191]), 'Header must start with a UTF-8 BOM');
            raw = native2unicode(bytes(4:end), 'UTF-8');
            testCase.verifySubstring(raw, '"$schema"');
            testCase.verifySubstring(raw, [char(181) 'V']);
            testCase.verifyFalse(contains(raw, 'ParticipantId'), ...
                'Single participant: no ParticipantId anywhere');
            hdr = loadbvrf(f, [], true);
            testCase.verifyEqual(hdr.Task.Name, 'Demo');
            testCase.verifyTrue(isfield(hdr.EEGModality, 'Grounds'));
        end

        function markersRoundTrip(testCase)
            srate = 100;
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'srate', srate, ...
                'duration', 5, 'markerInterval', 1);
            [~, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh');
            ev = A{1}.event;
            % start (sample 0) + stimuli at 100..400 + end (sample 499)
            testCase.verifyEqual([ev.bv_sample], [0 100 200 300 400 499]);
            testCase.verifyEqual([ev.latency], [ev.bv_sample] + 1);
            testCase.verifyEqual({ev([2 end-1]).type}, {'Stimulus/S1', 'Stimulus/S1'});
            testCase.verifyEqual(ev(1).bv_StartEndId, ev(end).bv_StartEndId);
            testCase.verifyNotEmpty(char(string(ev(1).bv_StartEndId)));
        end

        function noStimulusMarkers(testCase)
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'markerInterval', 0);
            [~, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh');
            testCase.verifyNumElements(A{1}.event, 2);
        end

        function impedancesRoundTrip(testCase)
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 3);
            [hdr, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh', 'flagImportImpedances', true);
            testCase.verifyTrue(isfield(hdr.EEGModality.BVRFFiles, 'ImpedanceFile'));
            imp = A{1}.etc.impedances;
            testCase.verifyEqual(fieldnames(imp)', {'Electrode', 'Ch1', 'Ch2', 'Ch3', 'Ref', 'Gnd'});
            v = str2double(string(imp.Ch1{1}));
            testCase.verifyGreaterThanOrEqual(v, 1);
            testCase.verifyLessThanOrEqual(v, 20);
        end

        function withoutImpedances(testCase)
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'flagImpedances', false);
            testCase.verifyFalse(isfile(fullfile(testCase.Dir, 'rec.bvri')));
            hdr = loadbvrf(fullfile(testCase.Dir, 'rec.bvrh'), [], true);
            testCase.verifyFalse(isfield(hdr.EEGModality.BVRFFiles, 'ImpedanceFile'));
        end

        function noReference(testCase)
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'reference', '');
            [hdr, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh');
            testCase.verifyFalse(isfield(hdr.EEGModality, 'References'));
            testCase.verifyEqual(A{1}.ref, 'unknown');
        end

        function twoParticipantsSplit(testCase)
            srate = 200; nChan = 3; amp = 50;
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', nChan, 'numParticipants', 2, ...
                'srate', srate, 'duration', 1, 'numericDataType', 'Double');
            [~, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh', 'flagImportImpedances', true);

            testCase.verifyNumElements(A, 2);
            testCase.verifyEqual({A{1}.subject, A{2}.subject}, {'P1', 'P2'});
            t = (0:srate-1) / srate;
            for p = 1:2
                f = 1 + 2 * ((p-1)*nChan + (0:nChan-1));     % global channel index
                testCase.verifyEqual(A{p}.data, amp * sin(2*pi*f' * t), 'AbsTol', 1e-9);
                % start + end markers (1 s recording: no stimulus at 1 s); they apply to all
                testCase.verifyNumElements(A{p}.event, 2);
            end
        end

        function otherReadersLoadIt(testCase)
            f = bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'numParticipants', 2, ...
                'duration', 1);
            [~, ids, data] = loadbvrf(f);
            testCase.verifyEqual(ids, {'P1'; 'P2'});
            testCase.verifySize(data{1}, [2 500]);
            ALLEEG = pop_loadbvrf(testCase.Dir, 'rec.bvrh');
            testCase.verifyNumElements(ALLEEG, 2);
        end

        function customChannelNames(testCase)
            bvrf_generate(testCase.Dir, 'rec', 'numChannels', 2, 'channelNames', {'Fz', 'Cz'});
            [~, A] = eeg_loadbvrf(testCase.Dir, 'rec.bvrh');
            testCase.verifyEqual({A{1}.chanlocs.labels}, {'Fz', 'Cz'});
        end

        function errors(testCase)
            testCase.verifyError(@() bvrf_generate(testCase.Dir, 'r', 'numChannels', 60, ...
                'srate', 200), 'bvrf_generate:Nyquist');
            testCase.verifyError(@() bvrf_generate(testCase.Dir, 'r', 'amplitude', 5000, ...
                'resolutionPerBit', 0.1), 'bvrf_generate:Range');
            testCase.verifyError(@() bvrf_generate(testCase.Dir, 'r', 'numericDataType', 'Float'), ...
                'bvrf_generate:NumericDataType');
            testCase.verifyError(@() bvrf_generate(testCase.Dir, 'r', 'numChannels', 2, ...
                'channelNames', {'A'}), 'bvrf_generate:ChannelNames');
        end

        function noArgumentsPrintsHelp(testCase)
            [txt, f] = evalc('bvrf_generate');
            testCase.verifyEmpty(f);
            testCase.verifySubstring(txt, 'bvrf_generate');
        end
    end
end
