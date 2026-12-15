% Lesson9_Students_plain.m
% Plain-script version of the live script Lesson9_Students.mlx, for
% computers on which the live script does not open. The text, code and
% exercises are the same; only the layout is different.
%
% How to use this file
% * Open it in the MATLAB Editor and set the Current Folder to the folder
%   "Lesson 9" (the folder that contains this file).
% * Run it one section at a time: click inside a section (each section
%   starts at a line that begins with %%) and press Ctrl+Enter (macOS:
%   Cmd+Enter), or click Run Section in the Editor tab.
% * Results appear in the Command Window, figures in figure windows.
% * The lesson text is in the comments. Marks such as *bold*, _italic_
%   and |code| are the formatting of the live script, and equations
%   are written in LaTeX between $$ signs.
% * Write your answers where it says "% >>> YOUR CODE HERE <<<".

%% Lesson 9 - Models: Behaviour, Encoding, Decoding and Population Dynamics
% *Processing and Interpretation of Neuroscience Data (860.053-MUW)* -
% Vered Kellner and Hugo Malagon Vina. Data property of V. Kellner and
% H. Malagon Vina.
%
% Lesson 7 asked "does this neuron respond?". Now we build *models*. A
% model is a simple rule that predicts one thing from another, for example
% the spike count of a neuron from what happened in the trial. Models can
% be fitted, compared and tested. But a model can also fit the data
% perfectly and still be wrong, so a large part of this lesson is about
% testing models honestly.
%
% # *Behaviour*: what does the mouse choose, and does it react to rewards?
% # *Encoding* models: which task variables explain the firing of a
% neuron? (generalised linear models, GLMs)
% # *Decoding* models: can we read out the outcome of a trial from the
% activity of the neurons? (classifiers)
% # *Overfitting*: why a decoder can "predict" the outcome from random
% numbers, and how cross-validation and regularisation protect us.
% # *Null distributions*: how do we know that a result is real?
% (shuffling and bootstrapping)
% # *Population dynamics*: how does the activity of all neurons together
% evolve during a trial? (principal component analysis, PCA)
%
% *Learning goals*
%
% * Quantify behaviour (choices, win-stay/lose-shift)
% * Fit and interpret a Poisson GLM of spike counts, including an
% interaction
% * Build a decoder and test it correctly: balanced accuracy,
% cross-validation, regularisation, confounds
% * Recognise overfitting, and protect an analysis against it
% * Build the right null distribution (what to shuffle, and why) and
% estimate uncertainty with the bootstrap
% * Visualise population activity with PCA
%
% *The task (reminder)*: the mouse stops a wheel for 1 s (trial start), a
% cue appears, it turns the wheel to the Gamble or the Safe side and gets
% the outcome ("reward period"). Safe = 1 drop with 90 %; Gamble = 4 drops
% with 75 % (block 1), 22.5 % (block 2) or 12.5 % (block 3).
%
% Toolboxes: Statistics and Machine Learning.

%% 0. Setup and data
% *Which trials?* This lesson uses two sets of trials:
%
% * |T|: all 179 trials in their real order. We need it whenever the order
% of the trials matters: consecutive trials (section 1.1) and the recent
% history of the session (section 5.2).
% * |V| = |T(T.Valid, :)|: the 176 valid trials (the mouse responded, blocks
% 1-3). All neural analyses use |V|: one row of |V| = one trial.
%
% *Random numbers*: shuffles, random splits and random "neurons" use random
% numbers. |rng(n)| fixes them. Every section that uses random numbers
% starts with its own |rng|, so its results do not change when you run it
% again, and they should match the slides.
clear; close all; clc
assert(isfolder('data'), ['Data folder not found. Set the Current Folder ' ...
    'to the "Lesson 9" folder and run again.'])
addpath('functions')
rng(1)
load(fullfile('data', 'SpikeTimes.mat'))       % spikeTimes (cell), sessionInfo
load(fullfile('data', 'Trials_Table.mat'))     % Trials_Table (event times in s)
T = Trials_Table;
V = T(T.Valid, :);                             % valid trials of blocks 1-3
nNeurons = numel(spikeTimes);
fprintf('%d neurons, %d trials (%d valid)\n', nNeurons, height(T), height(V));

%% 1. Behaviour first
% Neural data only make sense in the light of behaviour. Did the mouse
% follow the changes in reward probability?
blockChange = V.Trial(find(diff(V.Block)) + 1);
figure('Position', [100 100 1000 350])
tiledlayout(1, 3, 'TileSpacing', 'compact')
nexttile
plot(V.Trial, movmean(V.ChoseGamble, 10), 'k', 'LineWidth', 1.5); hold on
plot(V.Trial(V.Rewarded == 1), 1.05, 'g|')
plot(V.Trial(V.Rewarded == 0), -0.05, 'r|')
xline(blockChange, '--', 'HandleVisibility', 'off')
ylim([-0.1 1.1]); xlabel('Trial'); ylabel('P(gamble), 10-trial mean')
title('Choices')
nexttile
G = groupsummary(V, 'Block', 'mean', 'ChoseGamble');
bar(G.Block, G.mean_ChoseGamble); ylim([0 1])
xlabel('Block'); ylabel('P(gamble)'); title('Preference')
nexttile
G2 = groupsummary(V, {'Block', 'ChoseGamble'}, 'mean', 'Rewarded');
G2 = G2(G2.GroupCount >= 3, :);                       % ignore tiny groups
bar(categorical(compose('B%d %s', G2.Block, string(G2.ChoseGamble))), G2.mean_Rewarded)
ylabel('P(reward)'); title('Reward (1 = gamble)')

%% 1.1 Win-stay / lose-shift
% A classic readout of learning from rewards: after a reward, does the
% animal repeat its choice ("win-stay")? After no reward, does it switch
% ("lose-shift")? We look at pairs of consecutive trials, so we use |T|
% (all trials in their real order): consecutive trials must be neighbours
% in time.
arm = T.ChoseGamble; rew = T.Rewarded;
% arm(1:end-1) = trial t, arm(2:end) = trial t+1: pairs where BOTH have a choice
pairT    = find(~isnan(arm(1:end-1)) & ~isnan(arm(2:end)));   % first trial of each pair
% stay and afterWin have ONE ENTRY PER PAIR (not per trial)
stay     = arm(pairT + 1) == arm(pairT);
afterWin = rew(pairT) == 1;
winStay   = mean(stay(afterWin));
loseShift = mean(~stay(~afterWin));
fprintf('Win-stay %.0f%%, lose-shift %.0f%%\n', 100*winStay, 100*loseShift);

%% FOR YOU!! - L9-E.1
% # Compute win-stay and lose-shift separately for gamble and safe choices.
% Hint: |stay| and |afterWin| have one entry per pair of trials, and
% |armT = arm(pairT)| is the arm chosen in the first trial of each pair.
% Combine the masks: |stay(afterWin & armT == 1)| are the "stays" after a
% rewarded gamble choice.
% # (Optional) The time between the cue and the reward period
% (|Reward_s - Cue_s|) is the time the mouse needed to choose. Compare it
% between gamble and safe choices (plot the two distributions).
%
% *L9-Q.1* Is the mouse an outcome-driven learner? Is there a difference
% between the two arms after a loss? (Win-stay/lose-shift only looks one
% trial back. Compare it with the choices across the blocks in section 1.)

% >>> YOUR CODE HERE <<<

%% 2. Encoding: what drives the firing of a neuron?
% An *encoding model* predicts the activity of a neuron from what happened
% in the trial. The simplest one is a *regression*: the prediction is a
% baseline plus one term per task variable (a *predictor*), each with its
% own weight (a *coefficient*). Fitting the model means finding the
% coefficients that bring the predictions as close as possible to the
% data. A coefficient says how much the prediction changes when its
% predictor increases by 1 while all the other predictors stay the same.
%
% Spike counts are special: they are whole numbers (0, 1, 2, ...) and are
% never negative. A *Poisson GLM* (generalised linear model) respects this
% by modelling the logarithm of the expected count:
%
% $$\log E[\mathrm{count}] = b_0 + b_1\,\mathrm{Rewarded} + b_2\,\mathrm{Gamble} + b_3\,\mathrm{TrialNum}$$
%
% E[count] is the expected (average) count. Because of the log, effects
% *multiply*: |exp(b)| is a *rate ratio*. exp(b1) = 2 would mean twice as
% many spikes after a reward, exp(b1) = 0.5 half as many. |b0| is the
% baseline.
%
% * |Rewarded| (1 = reward, 0 = no reward) and |Gamble| (1 = gamble
% choice, 0 = safe) are 0/1 predictors.
% * |TrialNum| is a *nuisance* predictor: firing rates often drift slowly
% during a session (electrode drift, satiety, arousal). Without it, any
% variable that changes slowly during the session could "explain" that
% drift. It is z-scored (mean 0, SD 1), so its coefficient is the change
% per 1 SD of trial number (about 50 trials).
%
% In |fitglm| the model is written as a formula: |'Count ~ Rewarded +
% Gamble + TrialNum'| means "explain the column Count from the columns
% Rewarded, Gamble and TrialNum" (the baseline b0 is added automatically).
tWin = [0 1];                                      % time window: 0-1 s after the outcome
% A Poisson GLM needs spike COUNTS: the 2nd output of countSpikesInWindows
[~, cnt] = countSpikesInWindows(spikeTimes, V.Reward_s + tWin(1), V.Reward_s + tWin(2));
X = table(V.Rewarded, V.ChoseGamble, zscore(V.Trial), ...
    'VariableNames', {'Rewarded', 'Gamble', 'TrialNum'});
n = 60;
tblN = X; tblN.Count = cnt(:, n);
glm = fitglm(tblN, 'Count ~ Rewarded + Gamble + TrialNum', 'Distribution', 'poisson');
disp(glm.Coefficients)
fprintf('Rate ratios exp(b): %s\n', mat2str(exp(glm.Coefficients.Estimate'), 2));

%% 2.1 Reading the output
% |glm.Coefficients| has one row per predictor, plus the intercept (the
% baseline b0):
%
% * |Estimate|: the coefficient b, on the *log* scale; |exp(b)| is the
% rate ratio.
% * |SE| (standard error): how uncertain the estimate is. Roughly, the
% true value lies within +/- 2 SE of the estimate.
% * |tStat| = Estimate / SE: how many SEs the estimate lies away from 0.
% * |pValue|: the test of b = 0 *with all the other predictors in the
% model*.
%
% For neuron 60 this reads:
%
% * *Rewarded*: b = 1.87, exp(b) = 6.5 - about 6.5 times more spikes after
% a reward, with the choice and the trial number held fixed (an average
% over both choices: see section 2.3).
% * *Gamble*: b = -0.18, exp(b) = 0.83, p = 0.047 - perhaps slightly fewer
% spikes after a gamble choice. p is just below 0.05: weak evidence, do not
% build a story on it. (Section 2.3 shows why this number is misleading.)
% * *TrialNum*: b = -0.30, exp(b) = 0.74 - the neuron fires about a quarter
% less for every 50 trials: it slows down during the session.

%% 2.2 When two predictors tell the same story: collinearity
% What happens if we also add the block (1, 2, 3)? The blocks always come
% in the same order, so the block number grows together with the trial
% number: the two predictors are almost the same variable (the
% correlation is printed below). We fit two more models and compare them
% with the one of section 2: |glm2| with both TrialNum and Block, and
% |glm3| with Block instead of TrialNum.
X.Block = zscore(V.Block);
tblN.Block = X.Block;
glm2 = fitglm(tblN, 'Count ~ Rewarded + Gamble + TrialNum + Block', 'Distribution', 'poisson');
disp(glm2.Coefficients)
glm3 = fitglm(tblN, 'Count ~ Rewarded + Gamble + Block', 'Distribution', 'poisson');
fprintf('Block WITHOUT TrialNum (glm3): b = %.2f, SE = %.2f, p = %.1g\n', ...
    glm3.Coefficients{'Block', 'Estimate'}, glm3.Coefficients{'Block', 'SE'}, glm3.Coefficients{'Block', 'pValue'});
fprintf('Correlation Block vs TrialNum: r = %.2f\n', corr(V.Block, V.Trial));

%%
% * With both predictors (|glm2|) the SE of |TrialNum| more than doubles
% (0.04 -> 0.10), and |Block| gets p = 0.63. Yet without |TrialNum|
% (|glm3|) the block is "highly significant" (p = 7e-10).
% * The model cannot tell which of the two explains the slow decrease of
% the firing, because they carry the same information. Such correlated
% predictors are called *collinear*: they share the explained variance,
% and their coefficients become uncertain and unstable.
% * In one session in which the blocks always come in the same order,
% "block" and "time in the session" cannot be separated. This comes back
% in section 4 (L9-E.3) and in section 6.

%% 2.3 When the effect of one predictor depends on another: interactions
% The model of section 2 assumes that a reward multiplies the firing by the
% SAME factor after a gamble and after a safe choice. But a reward is not
% the same thing on both sides: 1 drop with 90 % on the safe side, 4 drops
% with 12.5-75 % on the gamble side - bigger, and less expected.
%
% First, the mean spike count of neuron 60 in the four combinations of
% choice and outcome (|groupsummary|, Lesson 6). The figure uses a *log*
% axis: on a log axis equal ratios are equal distances, so "the reward
% multiplies the firing by the same factor after both choices" means
% *parallel lines*.
%
% Then the model with an *interaction*. In a formula, |Rewarded*Gamble|
% means |Rewarded + Gamble + Rewarded:Gamble|. The interaction
% |Rewarded:Gamble| is the product of the two 0/1 predictors: it is 1 only
% for rewarded gamble trials, so its coefficient is the EXTRA reward effect
% after a gamble choice.
cellMeans = groupsummary(tblN, {'Gamble', 'Rewarded'}, {'mean', 'std'}, 'Count');
disp(cellMeans)
glmI = fitglm(tblN, 'Count ~ Rewarded*Gamble + TrialNum', 'Distribution', 'poisson');
disp(glmI.Coefficients)
bRew = glmI.Coefficients{'Rewarded', 'Estimate'};          % reward effect after a SAFE choice
bInt = glmI.Coefficients{'Rewarded:Gamble', 'Estimate'};   % EXTRA reward effect after a GAMBLE choice
fprintf('Interaction: b = %.2f, p = %.1g\n', bInt, glmI.Coefficients{'Rewarded:Gamble', 'pValue'});
fprintf('Reward rate ratio: %.1f after a safe choice, %.1f after a gamble choice\n', exp(bRew), exp(bRew + bInt));
figure; hold on
for g = [0 1]                                              % 0 = safe, 1 = gamble
    row = cellMeans(cellMeans.Gamble == g, :);             % the two rows of this choice (Rewarded = 0 and 1)
    semC = row.std_Count ./ sqrt(row.GroupCount);          % standard error of each mean
    errorbar(row.Rewarded, row.mean_Count, semC, 'o-', 'LineWidth', 2, 'MarkerSize', 8)
    % number of trials next to each point (left of the left point, right of the right point)
    text(-0.06, row.mean_Count(1), sprintf('n = %d', row.GroupCount(1)), 'HorizontalAlignment', 'right')
    text(1.06, row.mean_Count(2), sprintf('n = %d', row.GroupCount(2)))
end
set(gca, 'YScale', 'log', 'YTick', [0.5 1 2 5 10]); ylim([0.4 12])   % log axis with readable ticks
xlim([-0.3 1.4]); xticks([0 1]); xticklabels({'not rewarded', 'rewarded'})
ylabel('Neuron 60: mean spike count 0-1 s (log axis)')
legend('safe choice', 'gamble choice', 'Location', 'northwest')
title('Parallel lines would mean: no interaction')

%%
% * The lines are far from parallel: a reward multiplies the firing by
% about 2 after a safe choice and by about 11 after a gamble choice. The
% model of section 2 squeezed both into one average factor (6.5).
% * The "weak" Gamble effect of section 2.1 was an average of two opposite
% things: after a gamble choice the neuron fires very little when the
% reward is missing, and the most when it comes.
% * *Reading the coefficients changes*: with the interaction in the model,
% |Rewarded| is the reward effect after SAFE choices only (Gamble = 0), and
% |Gamble| the choice effect on UNREWARDED trials only (Rewarded = 0). The
% reward effect after a gamble choice is exp(b_Rewarded +
% b_Rewarded:Gamble). (These ratios differ somewhat from the ratios of the
% raw means, because the model also accounts for the slow drift,
% |TrialNum|.)
% * Why does the reward matter more after a gamble? The gamble reward is
% bigger (4 drops) and less expected; this task cannot tell the two apart.
% Also, rewarded gambles happen mostly in block 1 and unrewarded ones in
% block 2, so time in the session is mixed in (section 2.2).
% * Only 9 safe choices were unrewarded: the reward effect after safe
% choices rests on few trials and is uncertain.
% * Add the interactions that the design or your question gives a reason
% for, not every possible one: each one is another parameter to fit (the
% overfitting problem of section 4).
%
% *What can a GLM tell you that a t-test (Lesson 7) cannot?*
%
% * The effect of each variable *controlling for the others*: the reward
% effect of neuron 60 is not explained by the choice or by slow drift.
% * An effect size in meaningful units: a rate ratio ("11 times more spikes
% after a gamble reward").
% * Whether the effect of one variable depends on another (interactions).
% * Fitted to every neuron (see the homework): which variables each neuron
% encodes - often several at once.

%% 3. Decoding: reading the outcome from neurons
% Decoding asks the reverse question: given the activity of the neurons in
% one trial, can we predict its label (rewarded or not)? A decoder is a
% *classifier*: it learns from trials whose labels we know, and then
% guesses the labels of new trials.
%
% *First, a trap.* 70 % of the trials are rewarded. A "decoder" that
% always answers "rewarded" is right 70 % of the time without looking at
% any neuron! Plain accuracy is misleading when the classes are
% unbalanced. Use the *balanced accuracy* instead: the accuracy on the
% rewarded trials and the accuracy on the unrewarded trials, averaged. Its
% chance level is always 0.5. (The *AUC* of Lesson 7 is also 0.5 at
% chance.)
isRewarded = V.Rewarded;                 % the labels we decode (1 = rewarded)
nTrials = numel(isRewarded);
fprintf('Fraction rewarded: %.2f\n', mean(isRewarded));
alwaysYes = ones(size(isRewarded));
fprintf('"Always rewarded": accuracy %.2f, balanced accuracy %.2f\n', ...
    mean(alwaysYes == isRewarded), balancedAccuracy(isRewarded, alwaysYes));

%% 3.1 A decoder with one neuron: logistic regression
% *Logistic regression* is the GLM for 0/1 labels. It computes a weighted
% sum of the firing rate, |z = b0 + b1*rate|, and turns it into a
% probability with an S-shaped curve:
%
% $$P(\mathrm{rewarded}) = \frac{1}{1 + e^{-z}}$$
%
% A large z gives a probability close to 1, a very negative z a
% probability close to 0, and z = 0 gives 0.5. The decoder answers
% "rewarded" when P > 0.5. Training means finding the b0 and b1 that make
% the labels of the training trials as probable as possible. With many
% neurons there is one weight per neuron:
% |z = b0 + b1*rate1 + b2*rate2 + ...|.
%
% We fit the S-curve of neuron 60 (the reward neuron of Lesson 7) on all
% trials, and count how many trials it classifies correctly.
ratesPost = countSpikesInWindows(spikeTimes, V.Reward_s, V.Reward_s + 1);   % rates 0-1 s after the outcome, trials x neurons
r60 = ratesPost(:, 60);
lr60 = fitglm(r60, isRewarded, 'Distribution', 'binomial');   % logistic regression = binomial GLM
p60 = predict(lr60, r60);                  % P(rewarded) for every trial
guess60 = p60 > 0.5;                       % the decoder's answer (1 = "rewarded")
fprintf('Neuron 60, fitted and tested on the same trials: balanced accuracy %.2f\n', ...
    balancedAccuracy(isRewarded, guess60));
bLR = lr60.Coefficients.Estimate;          % bLR(1) = b0, bLR(2) = b1
rateCut = -bLR(1) / bLR(2);                % the rate where z = 0, i.e. P = 0.5
fprintf('b0 = %.2f, b1 = %.2f per Hz: "rewarded" above %.1f Hz\n', bLR(1), bLR(2), rateCut);
xr = linspace(0, max(r60), 200)';
correct60 = guess60 == isRewarded;
yj = isRewarded + 0.04*randn(nTrials, 1);  % small vertical jitter, to see overlapping points
figure; hold on
plot(xr, predict(lr60, xr), 'k', 'LineWidth', 2)
plot(r60(correct60), yj(correct60), 'o', 'Color', [0.2 0.6 0.4])
plot(r60(~correct60), yj(~correct60), 'x', 'Color', [0.85 0.2 0.1], 'MarkerSize', 8, 'LineWidth', 1.5)
yline(0.5, ':', 'HandleVisibility', 'off'); xline(rateCut, '--', 'HandleVisibility', 'off')
xlabel('Neuron 60: rate 0-1 s after the outcome (Hz)'); ylabel('P(rewarded)  /  true label')
legend('fitted S-curve', 'trial classified correctly', 'trial classified wrongly', 'Location', 'east')
title('Logistic regression with one neuron')

%%
% Each marker is a trial: rewarded trials at the top (1), unrewarded ones
% at the bottom (0). The S-curve gives P(rewarded) for each firing rate;
% the dashed line marks the rate where P = 0.5. Above it the decoder says
% "rewarded". Crosses are the trials it gets wrong.
%
% Is 0.84 an honest number? We tested the decoder on the same trials that
% we used to fit it. With one neuron (two numbers to fit, b0 and b1, for
% 176 trials) this is almost harmless. With many neurons it is a disaster,
% as the next section shows.

%% 4. Overfitting: random neurons "predict" the outcome
% An experiment. We create 150 *random* "neurons": their "firing rates"
% are random numbers drawn by the computer (Poisson counts with a mean of
% 5 spikes in the 1-s window, like neurons firing at 5 Hz). By
% construction they know NOTHING about the outcome.
%
% Then we do what looks natural: fit a logistic-regression decoder on all
% trials and count how many trials it classifies correctly, on those same
% trials. We start with 1 random neuron and add more and more.
% (|fitclinear| fits a logistic regression to many neurons at once;
% |'Lambda', 1e-6| means practically no regularisation, see section 4.2.)
rng(2)                                         % fixed random numbers (another number = other random neurons)
fakeRates = poissrnd(5, nTrials, 150);         % 150 random "neurons": no link to the outcome
nFake = [1 5 10 20 40 60 80 100 120 150];      % how many random neurons we use
accSame = zeros(size(nFake));
for i = 1:numel(nFake)
    Xf = zscore(fakeRates(:, 1:nFake(i)));     % z-score each neuron (as decodeCV does)
    mdl = fitclinear(Xf, isRewarded, 'Learner', 'logistic', 'Lambda', 1e-6, 'Solver', 'lbfgs');
    accSame(i) = balancedAccuracy(isRewarded, predict(mdl, Xf));   % tested on the SAME trials
end
disp(table(nFake', accSame', 'VariableNames', {'RandomNeurons', 'AccuracySameTrials'}))
figure
plot(nFake, accSame, 'o-', 'LineWidth', 2)
yline(0.5, 'k--', 'chance')
ylim([0.3 1.05]); xlabel('Number of random neurons'); ylabel('Balanced accuracy (same trials)')
title('Random neurons "predict" the outcome')

%%
% With 100 random neurons or more, the decoder classifies *every* trial
% correctly. Did we discover reward neurons? No - the neurons are random
% numbers! This is *overfitting*:
%
% * Each neuron gets its own weight. With 100 neurons the decoder has 101
% numbers to adjust for 176 labels: enough freedom to find weights that
% put every training trial on the right side, whatever the labels are.
% * The decoder has *memorised* the training trials, like a student who
% learns the answers of one exam by heart without understanding anything:
% perfect on that exam, useless on a new one.
% * Rule of thumb (Cover, 1965): once a linear decoder has about half as
% many inputs (neurons) as there are trials, it can often separate even
% random labels perfectly; with more inputs, almost always. Here: 176
% trials, about 88 neurons.
%
% Real recordings often have as many neurons as trials, or more, so this
% is not a toy problem. Two controls protect us: cross-validation (4.1)
% and regularisation (4.2).

%% 4.1 Control 1: cross-validation
% The cure is simple: never test a model on the trials it was trained on.
% In *5-fold cross-validation* the trials are split into 5 parts. The
% decoder is trained on 4 parts and tested on the 5th, which it has never
% seen; this is repeated 5 times, so that every trial is tested exactly
% once. |decodeCV| does all of this (open |decodeCV.m|) and returns the
% balanced accuracy on the test trials.
rng(3)                                         % the folds are drawn at random
accTest = zeros(size(nFake));
for i = 1:numel(nFake)
    accTest(i) = decodeCV(fakeRates(:, 1:nFake(i)), isRewarded, 5, 1e-6);   % 5 folds, lambda = 1e-6
end
disp(table(nFake', accSame', accTest', 'VariableNames', {'RandomNeurons', 'SameTrials', 'CrossValidated'}))
figure; hold on
plot(nFake, accSame, 'o-', 'LineWidth', 2)
plot(nFake, accTest, 's-', 'LineWidth', 2)
yline(0.5, 'k--', 'chance', 'LabelHorizontalAlignment', 'center', 'HandleVisibility', 'off')
ylim([0.3 1.05]); xlabel('Number of random neurons'); ylabel('Balanced accuracy')
legend('tested on the training trials', 'tested on new trials (cross-validated)', 'Location', 'northwest')
title('Cross-validation unmasks the random neurons')

%%
% Tested on new trials, the random neurons stay at chance (about 0.5)
% however many we use: they predict nothing, and cross-validation says so.
% (Chance results scatter around 0.5 with a finite number of trials; see
% section 5.)
%
% *A real neuron, tested honestly.* Neuron 60 with cross-validation, plus
% a *null distribution*: we shuffle the labels (rewarded / unrewarded) 200
% times and repeat the whole cross-validated decoding each time. This
% shows which results we get when there is nothing to find. For the null
% we use the AUC of the decoder (2nd output of |decodeCV|; 0.5 = chance,
% as in Lesson 7). Why not the balanced accuracy? With shuffled labels a
% one-neuron decoder usually answers "rewarded" for every trial (70 % of
% the trials are), so its balanced accuracy is exactly 0.5 most of the
% time. The AUC is computed from the probabilities P(rewarded) and shows
% how chance results spread. The p-value is the fraction of shuffles that
% reach the real AUC (section 5 looks at null distributions in detail).
rng(4)
[bacc60, auc60] = decodeCV(ratesPost(:, 60), isRewarded, 5);
nShuf = 200; nullAUC = zeros(nShuf, 1);
for i = 1:nShuf
    [~, nullAUC(i)] = decodeCV(ratesPost(:, 60), isRewarded(randperm(nTrials)), 5);
end
pDec = (sum(nullAUC >= auc60) + 1) / (nShuf + 1);
fprintf('Neuron 60, cross-validated: balanced accuracy %.2f, AUC %.2f, p = %.3f\n', bacc60, auc60, pDec);
fprintf('Null AUC: mean %.2f, 95%% of the shuffles between %.2f and %.2f\n', ...
    mean(nullAUC), prctile(nullAUC, 2.5), prctile(nullAUC, 97.5));
figure; histogram(nullAUC, 20); xline(auc60, 'r', 'LineWidth', 2)
xlabel('AUC of the cross-validated decoder'); ylabel('Shuffles')
title('Neuron 60: shuffled-label null distribution (red = real)')

%%
% Neuron 60 keeps its performance on new trials: its information is real.
% No shuffle reaches its AUC, so p = (0 + 1) / (200 + 1) = 0.005, the
% smallest p-value possible with 200 shuffles. (We add 1 to both counts
% because the real labels are one of the possible orders too.)

%% 4.2 Control 2: regularisation (ridge)
% Overfitting needs large, finely tuned weights. *Ridge regularisation*
% adds a cost for large weights: training now looks for weights that
% classify the training trials well AND stay small. |lambda| sets how much
% the size of the weights counts:
%
% * |lambda| tiny (1e-6): no penalty; the decoder can memorise.
% * |lambda| moderate: the decoder can only use patterns that are strong
% and consistent across many trials.
% * |lambda| huge: all weights are pushed to 0 and the decoder gives the
% same answer for every trial (*underfitting*: too simple to find even the
% real information).
%
% We train decoders with lambdas from 1e-6 to 100, once on the 150 random
% neurons and once on the 141 real neurons, and look at the accuracy on
% the training trials and on the test trials (both from |decodeCV|: its
% 4th output is the accuracy on the training trials).
rng(5)
lambdas = logspace(-6, 2, 9);                        % 9 values from 1e-6 to 1e2, equally spaced on a log scale
[fkTr, fkTe, reTr, reTe] = deal(zeros(size(lambdas)));   % deal: give the same value to several variables
for i = 1:numel(lambdas)
    [fkTe(i), ~, ~, fkTr(i)] = decodeCV(fakeRates, isRewarded, 5, lambdas(i));
    [reTe(i), ~, ~, reTr(i)] = decodeCV(ratesPost, isRewarded, 5, lambdas(i));
end
disp(table(lambdas', fkTr', fkTe', reTr', reTe', 'VariableNames', ...
    {'lambda', 'RandomTrain', 'RandomTest', 'RealTrain', 'RealTest'}))
figure('Position', [100 100 1000 380])
tiledlayout(1, 2, 'TileSpacing', 'compact')
nexttile
semilogx(lambdas, fkTr, 'o--', lambdas, fkTe, 's-', 'LineWidth', 2)
yline(0.5, 'k:'); ylim([0.4 1.05]); xlabel('\lambda (ridge)'); ylabel('Balanced accuracy')
title('150 random neurons')
nexttile
semilogx(lambdas, reTr, 'o--', lambdas, reTe, 's-', 'LineWidth', 2)
yline(0.5, 'k:'); ylim([0.4 1.05]); xlabel('\lambda (ridge)')
title('141 real neurons')
lg = legend('training trials', 'test trials', 'Orientation', 'horizontal');
lg.Layout.Tile = 'south';                            % one legend below both panels

%%
% * *Random neurons* (left): with a tiny lambda they reach 100 % on the
% training trials. A strong enough penalty (lambda = 1) stops the
% memorising: the training accuracy falls to about 0.5, where it belongs. On
% the test trials they are at chance for every lambda.
% * *Real neurons* (right): the test accuracy stays around 0.9 over a wide
% range of lambdas: the information is real and survives the penalty. At
% lambda = 1 the training accuracy is still far above chance. Only huge
% lambdas (10 and more) push everything to 0.5: underfitting.
% * The gap between training and test accuracy measures the overfitting.
% Regularisation makes the gap smaller; cross-validation measures the
% performance honestly. Use both. The lambda itself must be chosen with
% cross-validation inside the training trials (*nested* cross-validation,
% homework).

%% FOR YOU!! - L9-E.2
% # *Cross-validation by hand.* Split the trials at random into two halves
% and train a decoder on the first half, using all 150 random neurons
% (|fakeRates|). Compute its balanced accuracy on the training half and on
% the test half. A skeleton is given below: select it, uncomment it
% (Ctrl+T) and fill in the |___|.
% # (Optional) *Hide a real neuron among random ones.* Decode the outcome
% with |decodeCV| (5 folds, lambda = 1e-6) from neuron 60 alone, and from
% neuron 60 together with 10, 50 and 150 random neurons:
% |[ratesPost(:, 60), fakeRates(:, 1:k)]|. What happens to the test
% accuracy?
%
% What do you conclude about training accuracy, and about adding neurons
% "just in case"?

% idx = randperm(nTrials);                        % the trials in random order
% trainIdx = idx(1:88);  testIdx = idx(89:end);   % two halves
% mu = mean(fakeRates(trainIdx, :));  sd = std(fakeRates(trainIdx, :));   % z-score with the TRAINING trials only
% Xtr = (fakeRates(trainIdx, :) - mu) ./ sd;
% Xte = (fakeRates(testIdx, :) - mu) ./ sd;
% mdl = fitclinear(Xtr, isRewarded(___), 'Learner', 'logistic', 'Lambda', 1e-6, 'Solver', 'lbfgs');
% accTrainHalf = balancedAccuracy(isRewarded(trainIdx), predict(mdl, ___))
% accTestHalf  = balancedAccuracy(isRewarded(___), predict(mdl, Xte))

% >>> YOUR CODE HERE <<<

%% 4.3 Neuron-dropping curve (demo)
% *Demo:* run it and look at the result (it takes a few seconds).
%
% Now that we know how to test a decoder honestly: how does the
% cross-validated performance grow with the number of REAL neurons? This
% is a *neuron-dropping curve*. The neurons are drawn at random many times
% (the order of the columns in |STMtx| means nothing).
rng(6)
sizes = [1 2 5 10 20 40 80 141];
nDraw = 20;
accN = nan(numel(sizes), nDraw);
for s = 1:numel(sizes)
    for d = 1:nDraw
        pick = randperm(nNeurons, sizes(s));
        accN(s, d) = decodeCV(ratesPost(:, pick), isRewarded, 5, 1e-2);   % lambda = 1e-2: a reasonable (not tuned) value, see 4.2
    end
end
fprintf('Mean balanced accuracy: 1 neuron %.2f, 10 neurons %.2f, all 141 neurons %.2f\n', ...
    mean(accN(sizes == 1, :)), mean(accN(sizes == 10, :)), mean(accN(sizes == 141, :)));
figure
errorbar(sizes, mean(accN, 2), std(accN, 0, 2), 'o-', 'LineWidth', 1.5)
set(gca, 'XScale', 'log'); yline(0.5, 'k--', 'chance')
xlabel('Number of neurons'); ylabel('Balanced accuracy (test)')
title('Decoding the outcome: neuron-dropping curve')

%% FOR YOU!! - L9-E.3
% Decode the *choice* (|V.ChoseGamble|) from the population in the 0.6 s
% *before* the outcome. Use NEW variable names (e.g. |ratesPre|): do not
% overwrite |ratesPost| or |isRewarded|, the next sections use them.
%
% # Use all valid trials. What balanced accuracy do you get?
% # Now use only trials of block 2 (where the mouse chose both arms about
% equally often). Does the accuracy drop?
%
% *L9-Q.2* Choice is strongly correlated with the block (gamble in block
% 1, safe in block 3). Why can this *confound* inflate the decoding of
% choice in (1)? How does (2) control for it?
b2 = V.Block == 2;       % block-2 trials (also used in L9-X.1)

% >>> YOUR CODE HERE <<<

%% 5. Null distributions: shuffling and bootstrapping
% Every number in this lesson (a balanced accuracy of 0.84, an AUC of
% 0.89, a correlation of 0.4) is meaningless without a reference: *what
% would we get if there were nothing to find?* That reference is the
% *null distribution*. The theoretical chance level (0.5) is NOT enough:
%
% * with a finite number of trials, chance results scatter around 0.5;
% * the analysis itself can be biased, so its chance level is not 0.5;
% * the data have structure (blocks, slow drift, autocorrelation) that
% creates relationships nobody is interested in.
%
% A *surrogate* data set is built by shuffling the data so that it destroys
% *exactly* the relationship we test and keeps everything else. Two rules:
%
% # The surrogate data go through the WHOLE analysis, exactly like the
% real data.
% # The null hypothesis decides WHAT you shuffle.

%% 5.1 Rule 1: shuffle the whole pipeline (double dipping)
% A tempting shortcut: pick the 10 neurons that best separate rewarded
% from unrewarded trials (AUC on ALL trials), then cross-validate a decoder
% on those 10. The test trials were already used to choose the neurons, so
% the decoder has seen them: this is *double dipping* (circular analysis).
% Running the same pipeline on shuffled labels shows how big the bias is.
rng(7)
nBest = 10;
% maxk(x, n): the n largest values (2nd output: their positions = neurons)
[~, best] = maxk(abs(aucColumns(ratesPost, isRewarded) - 0.5), nBest);
baccDip = decodeCV(ratesPost(:, best), isRewarded, 5, 1e-2);
nShuf = 100;
nullDip = zeros(nShuf, 1);
for i = 1:nShuf
    ySh = isRewarded(randperm(nTrials));                                % no information left...
    [~, bestSh] = maxk(abs(aucColumns(ratesPost, ySh) - 0.5), nBest);   % ...same selection
    nullDip(i) = decodeCV(ratesPost(:, bestSh), ySh, 5, 1e-2);          % ...same decoder
end
fprintf('Double dipping: real %.2f, shuffled labels %.2f on average (not 0.50!)\n', ...
    baccDip, mean(nullDip));
figure
histogram(nullDip, 0.3:0.02:1); hold on
xline(0.5, '--', 'theoretical chance', 'LabelVerticalAlignment', 'middle')
xline(mean(nullDip), 'b', 'chance of THIS pipeline', 'LabelVerticalAlignment', 'middle')
xline(baccDip, 'r', 'real', 'LineWidth', 2)
xlabel('Balanced accuracy'); ylabel('Shuffles')
title('Selection + decoding on shuffled labels')

%%
% Two lessons: (1) the accuracy of a double-dipped decoder is inflated
% and cannot be reported; (2) a null built by running the *whole*
% pipeline on shuffled data has the same bias, so the p-value stays
% honest. A null built from a shortcut (e.g. "chance = 0.5") does not.
% The honest decoder selects neurons inside each training fold (homework).

%% 5.2 Rule 2: what to shuffle? Trials are not independent (demo)
% *Demo:* the teacher explains section 5.2. Read the conclusion (the text
% below the figure) carefully.
%
% Question: does the firing of the neurons *before the cue* depend on how
% much reward the mouse got recently? For every trial we compute the
% *recent reward rate*: the fraction of rewarded trials among the 10
% previous trials (win-stay/lose-shift looked only one trial back). Then
% we correlate it with the firing of each neuron in the 1 s before the cue.
%
% The recent reward rate changes slowly: neighbouring trials share 9 of
% their 10 previous trials. Firing rates also change slowly (drift,
% arousal). Two slowly changing signals are often correlated by pure
% chance. Three nulls, from naive to strict:
%
% * *Trial permutation*: shuffle the order of the trials. This destroys
% the slow structure, so it assumes that the trials are independent.
% * *Circular shift*: rotate the reward-rate sequence by a random number
% of trials (the end wraps around to the start). It keeps the slow
% structure and only breaks the alignment with the neurons.
% * *Pseudo-sessions*: replay the session with the same choices but new
% "coin flips" for the outcomes, drawn with the reward probabilities of
% the task, and recompute the reward rate. This keeps everything the task
% imposes (blocks, probabilities, the mouse's choices); only the link to
% the rewards the mouse actually got is gone (Harris 2020, "Nonsense
% correlations in neuroscience").
rng(8)
recentT = [NaN; movmean(T.Rewarded(1:end-1), [9 0])];   % fraction rewarded in the 10 previous trials (rows of T)
recent = recentT(T.Valid);                       % rows of V
hasHist = ~isnan(recent);                        % the first trial has no history
rPre = countSpikesInWindows(spikeTimes, V.Cue_s - 1, V.Cue_s);   % rates in the 1 s before the cue, trials x neurons
rec = recent(hasHist); rPreH = rPre(hasHist, :); nH = numel(rec);
rObs = corr(rec, rPreH);                         % 1 x neurons
% reward probability of the chosen arm on every trial (the task design)
pChosen = T.ProbSafe / 100;
pChosen(T.ChoseGamble == 1) = T.ProbGamble(T.ChoseGamble == 1) / 100;
pChosen(isnan(T.ChoseGamble)) = 0;               % no choice, no reward
nNull = 500;
[nullPerm, nullCirc, nullPseudo] = deal(zeros(nH, nNull));
for i = 1:nNull
    nullPerm(:, i) = rec(randperm(nH));
    nullCirc(:, i) = circshift(rec, randi(round([0.1 0.9]*nH)));   % circshift: rotate the vector
    rewSim = double(rand(height(T), 1) < pChosen);                % new coin flips for every trial
    simT = [NaN; movmean(rewSim(1:end-1), [9 0])];
    sim = simT(T.Valid); nullPseudo(:, i) = sim(hasHist);
end
nulls = {corr(nullPerm, rPreH), corr(nullCirc, rPreH), corr(nullPseudo, rPreH)};   % nNull x neurons
nullNames = {'trial permutation', 'circular shift', 'pseudo-sessions'};
pNull = zeros(nNeurons, 3); nSig = zeros(1, 3);
for j = 1:3
    pNull(:, j) = (sum(abs(nulls{j}) >= abs(rObs)) + 1) / (nNull + 1);
    pNull(isnan(rObs), j) = NaN;                        % silent neurons: no test
    nSig(j) = sum(fdr_bh(pNull(:, j), 0.05));
    fprintf('%-18s: %3d of %d neurons correlate with the recent reward rate (FDR)\n', ...
        nullNames{j}, nSig(j), nNeurons);
end

%%
% Neuron 78, the unit that is lost at ~850 s (Lesson 7), against the
% three nulls:
n = 78;
fprintf('Neuron %d: r = %.2f; p = %.3f (trial permutation), %.2f (circular shift), %.2f (pseudo-sessions)\n', ...
    n, rObs(n), pNull(n, :));
figure('Position', [100 100 800 650])
tiledlayout(2, 1, 'TileSpacing', 'compact')
nexttile
yyaxis left;  plot(V.Trial(hasHist), rec, 'LineWidth', 1.5); ylabel('Recent reward rate')   % yyaxis: two y axes in one plot
yyaxis right; plot(V.Trial(hasHist), rPreH(:, n)); ylabel(sprintf('Neuron %d rate (Hz)', n))
xlabel('Trial'); title(sprintf('r = %.2f', rObs(n)))
nexttile; hold on
for j = 1:3
    histogram(nulls{j}(:, n), -1:0.05:1, 'Normalization', 'probability', 'DisplayStyle', 'stairs', 'LineWidth', 1.5)
end
xline(rObs(n), 'r', 'LineWidth', 2)
yl = ylim; ylim([0 1.7*yl(2)])                          % room for the legend
legend([nullNames, {'real'}], 'Location', 'north', 'NumColumns', 2)
xlabel('Correlation with the recent reward rate'); ylabel('Fraction'); title('Three null distributions')

%%
% Same data, same statistic, three answers: with the trial-permutation
% null about 30 % of the neurons "track the reward history"; with the
% two nulls that keep the slow structure, none does. The correlations are
% real numbers, but they are what two slowly changing signals produce by
% chance. *The null must keep every structure that is not part of your
% hypothesis.* Other common shuffles:
%
% * *Stratified / within-block permutation*: shuffle labels only inside
% each block (or session, animal) - controls for that grouping (L9-E.4).
% * *Spike-time jitter* (e.g. +/- 5 ms): keeps the slow firing rate,
% destroys fine timing - the null for synchrony and CCG peaks (Lesson 7).
% * *ISI shuffle*: keeps the ISI distribution, destroys their order -
% tests bursts and rhythms.
% * *Shuffling trials of one neuron against another* (keeping conditions):
% destroys noise correlations, keeps tuning.
%
% How many shuffles? The smallest p-value you can get is |1/(nShuf + 1)|:
% 100 shuffles give at best p = 1/101, about 0.01. To survive a correction
% over 141 neurons you need thousands.

%% 5.3 Bootstrap: how precise is my estimate?
% A permutation test asks: *could this result come from a world without an
% effect?* The *bootstrap* asks a different question: *how much would my
% estimate change if I repeated the experiment?* We resample the trials
% WITH replacement (same number of trials), recompute the statistic, and
% repeat. The spread of the bootstrap values gives a *confidence
% interval*. The permutation null is centred on "no effect", the bootstrap
% distribution on the observed value.
rng(9)
i1 = find(isRewarded == 1); i0 = find(isRewarded == 0);
aucObs = aucFromSamples(r60(i1), r60(i0));
nBoot = 2000;
[bootAUC, permAUC] = deal(zeros(nBoot, 1));
for b = 1:nBoot
    s1 = i1(randi(numel(i1), numel(i1), 1));     % resample each class separately
    s0 = i0(randi(numel(i0), numel(i0), 1));     % (keeps the 70/30 proportion)
    bootAUC(b) = aucFromSamples(r60(s1), r60(s0));
    ySh = isRewarded(randperm(nTrials));
    permAUC(b) = aucFromSamples(r60(ySh == 1), r60(ySh == 0));
end
ci95 = prctile(bootAUC, [2.5 97.5]);     % prctile: the values below which 2.5 % and 97.5 % of the data lie
pPerm = (sum(abs(permAUC - 0.5) >= abs(aucObs - 0.5)) + 1) / (nBoot + 1);
fprintf('Neuron 60: AUC = %.2f, 95%% bootstrap CI [%.2f %.2f], permutation p = %.4f\n', ...
    aucObs, ci95, pPerm);
figure; hold on
histogram(permAUC, 0:0.01:1, 'FaceColor', [0.6 0.6 0.6])
histogram(bootAUC, 0:0.01:1, 'FaceColor', [0.9 0.4 0.2])
xline(aucObs, 'r', 'LineWidth', 2); xline(ci95, 'r--')
legend('permutation null (is there an effect?)', 'bootstrap (how precise?)', ...
    'observed', '95% CI', 'Location', 'northwest')
xlabel('AUC rewarded vs unrewarded'); ylabel('Count')

%%
% * *Resample the right unit.* Here trials, because the claim is about
% neuron 60. For a claim about the population, resample *neurons*; for
% mice, resample *animals* (hierarchical bootstrap). Resampling trials
% pooled across animals is pseudoreplication (Lesson 7).
% * MATLAB's |bootci| does this in one line (homework); its default is a
% refined interval called 'bca'.

%% FOR YOU!! - L9-E.4
% # *Bootstrap*: compute 95 % confidence intervals for the win-stay and
% lose-shift rates of section 1.1 by resampling the trial pairs with
% replacement 2000 times. Is lose-shift different from 50 %? Hint: in each
% repetition |s = randi(nP, nP, 1)| (nP = number of pairs) picks pairs with
% replacement; then compute win-stay from |stay(s)| and |afterWin(s)|.
% # (Optional) *Within-block shuffle*: decode the choice (|V.ChoseGamble|)
% from the firing rates in the 0.6 s before the outcome, using all valid
% trials (as in L9-E.3). Build two nulls with 30 shuffles each: (a)
% shuffle the choices across all trials; (b) shuffle the choices only
% *within* each block. Plot both nulls and the real value. Code for one
% within-block shuffle:
%
%   chW = ch;                                 % ch = V.ChoseGamble
%   for bk = 1:3
%       ix = find(V.Block == bk);             % the trials of this block
%       chW(ix) = ch(ix(randperm(numel(ix))));    % shuffled among themselves
%   end
%
% *L9-Q.3* Why is null (b) above 0.5? What does it mean if the real value
% is above null (a) but inside null (b)? Which question does a permutation
% p-value answer, and which one a bootstrap confidence interval?

% >>> YOUR CODE HERE <<<

%% 6. Population dynamics with PCA (demo)
% *Demo:* run sections 6 and 6.1 while the teacher explains; your task is
% L9-E.5.
%
% Each moment of the trial is a point in a 141-dimensional space (one axis
% per neuron). PCA finds the few directions that capture most of the
% variance, so we can *see* the population state move through the trial:
% a *neural trajectory*.
%
% First we count the spikes of every neuron in 100-ms bins around the
% outcome, in every trial. The counts go into a *3-D array*
% |cntBins(trial, bin, neuron)|: a stack of trials x bins matrices, one
% per neuron. Then we average the trials of four conditions, z-score each
% neuron, and run PCA on the (conditions x time) by neurons matrix.
pre = 2; post = 2.5; step = 0.1;
aligned = cell(height(V), nNeurons);
for k = 1:nNeurons
    aligned(:, k) = alignSpikes(spikeTimes{k}, V.Reward_s, pre, post);
end
edges = -pre:step:post;
cntBins = zeros(height(V), numel(edges) - 1, nNeurons);
for k = 1:nNeurons
    for tr = 1:height(V)
        cntBins(tr, :, k) = histcounts(aligned{tr, k}, edges);
    end
end
conds = {V.ChoseGamble == 1 & V.Rewarded == 1, V.ChoseGamble == 1 & V.Rewarded == 0, ...
         V.ChoseGamble == 0 & V.Rewarded == 1, V.ChoseGamble == 0 & V.Rewarded == 0};
condNames = {'gamble rewarded', 'gamble unrewarded', 'safe rewarded', 'safe unrewarded'};
rateBins = cntBins / step;                                    % trials x bins x neurons
tb = edges(1:end-1) + step/2;
nBins = numel(tb);
M = zeros(4*nBins, nNeurons);
for c = 1:4
    m = squeeze(mean(rateBins(conds{c}, :, :), 1));          % mean over trials -> bins x neurons
    % stack the 4 conditions below each other: rows (c-1)*nBins+1 ... c*nBins
    M((c-1)*nBins + (1:nBins), :) = movmean(m, 3, 1);        % light smoothing along time
end
Mz = (M - mean(M)) ./ (std(M) + eps);
[coeff, score, ~, ~, explained] = pca(Mz);
fprintf('Variance explained by PC1-3: %.0f%%, %.0f%%, %.0f%%\n', explained(1:3));
cols = [0.9 0.5 0.1; 0.6 0.3 0.1; 0.2 0.6 0.9; 0.1 0.3 0.5];
figure('Position', [100 100 1000 400])
tiledlayout(1, 2)
nexttile; hold on
for c = 1:4
    sc = score((c-1)*nBins + (1:nBins), :);                  % the rows of condition c
    plot(tb, sc(:, 1), 'Color', cols(c, :), 'LineWidth', 1.5)
end
xline(0, 'k--'); xlabel('Time from outcome (s)'); ylabel('PC1'); legend(condNames, 'Location', 'best')
nexttile; hold on
for c = 1:4
    sc = score((c-1)*nBins + (1:nBins), :);
    plot(sc(:, 1), sc(:, 2), 'Color', cols(c, :), 'LineWidth', 1.5)
    [~, iT0] = min(abs(tb));                                  % bin closest to the outcome (t = 0)
    plot(sc(iT0, 1), sc(iT0, 2), 'o', 'MarkerFaceColor', cols(c, :), 'MarkerEdgeColor', 'k')
    plot(sc(1, 1), sc(1, 2), 's', 'Color', cols(c, :))
end
xlabel('PC1'); ylabel('PC2'); title('Square = -2 s, circle = outcome')

%%
% *Look carefully*: PC1 separates gamble from safe trials at ALL times,
% even 2 s before the outcome. It also separates rewarded from unrewarded
% *gamble* trials before the outcome: rewarded gambles come mostly from
% block 1, unrewarded ones from block 2. Gamble trials happen mostly early
% in the session, so PC1 probably reflects slow drift or the block, not
% the choice or the outcome (compare L9-E.3 and section 2.2). Where is the
% outcome? You will find it in L9-E.5.

%% 6.1 What is behind a PC? Loadings and contributions (demo)
% |pca| returns more than the scores:
%
% * |coeff| (neurons x PCs): the *loadings*. Column k holds one weight per
% neuron: PCk is a weighted sum of the z-scored neurons,
% |score(:, k) = Mz * coeff(:, k)| (|Mz| is already centred).
% * |score| (rows x PCs): the *projections* - the trajectories we plotted.
% * |explained|: % of the variance captured by each PC.
%
% The *contribution* of neuron i to PCk is its squared loading,
% |100 * coeff(i, k)^2| %. For each PC they sum to 100 % (the columns of
% |coeff| have length 1). The *sign* gives the direction: neurons with the
% same sign go up and down together along the PC. The overall sign of a PC
% is arbitrary (PC1 and -PC1 are the same axis).
contribPC1 = 100 * coeff(:, 1).^2;             % % contribution of each neuron to PC1
[~, orderPC1] = sort(contribPC1, 'descend');   % neuron numbers, largest contribution first
topN = orderPC1(1:10);
disp(table(topN, coeff(topN, 1), contribPC1(topN), ...
    'VariableNames', {'Neuron', 'LoadingPC1', 'ContributionPct'}))
fprintf('The top 10 neurons make up %.0f%% of PC1\n', sum(contribPC1(topN)));
figure('Position', [100 100 900 330])
stem(1:nNeurons, coeff(:, 1), 'filled', 'MarkerSize', 3)
xlabel('Neuron'); ylabel('Loading on PC1'); title('What PC1 is made of: one weight per neuron')

%%
% Two things to notice:
%
% * PC1 is spread over many neurons: the top 10 have almost the same
% weight (~2 % each) and together make up only about a fifth of PC1. A PC
% is usually a pattern shared by many neurons, not a handful of "PC1
% neurons".
% * Among the top neurons is *78*, the unit that stops firing at ~850 s
% (Lesson 7, L7-E.1). Together with the gamble/safe split at all times,
% this fits the idea that PC1 largely captures slow changes over the
% session (drift), not the outcome.

%% FOR YOU!! - L9-E.5
% # Plot the trajectories in 3D (PC1-PC3) and rotate the figure. Which PC
% separates rewarded from unrewarded trials after the outcome? Hint: copy
% the second loop of section 6 and replace the |plot(...)| of the
% trajectory by |plot3(sc(:, 1), sc(:, 2), sc(:, 3), ...)|; then |view(3)|
% and the rotate button of the figure.
% # Plot the variance explained by the first 10 PCs (|explained|). How
% many dimensions does this population activity need?
% # (Optional) Repeat 6.1 for the PC that separates rewarded from
% unrewarded trials (part 1). Which neurons contribute most? Where does
% neuron 60 (the strong reward neuron of Lesson 7) rank on this PC, and
% where on PC1? Hint: |find(orderPC1 == 60)| gives the rank of neuron 60
% on PC1.

% >>> YOUR CODE HERE <<<

%% HOMEWORK (optional)
% # *Encoding across the population*: fit the GLM of section 2 to every
% neuron (loop over the neurons, skip those with fewer than 20 spikes),
% correct the p-values of Rewarded and Gamble with |fdr_bh| and plot the %
% of neurons encoding each. Then repeat for the window *before* the
% outcome (-0.6 to 0 s). Is |Rewarded| still "encoded"? What would it mean
% if it were? Then add the interaction of section 2.3 (|Rewarded*Gamble|):
% in how many neurons does it survive the correction?
% # *Overdispersion*: real spike counts vary more than a Poisson
% distribution allows. Refit the GLM of neuron 60 with
% |fitglm(..., 'DispersionFlag', true)|. Which coefficients change, and
% which p-values? What happens to the p = 0.047 of |Gamble|?
% # *Random neurons and the number of trials*: repeat the experiment of
% section 4 with only the first 50 and the first 100 trials. How many
% random neurons do you now need for 100 % accuracy on the same trials?
% (Rule of thumb of section 4.)
% # *Nested cross-validation*: choosing the "best 10 neurons" (5.1) or the
% best lambda (4.2) on all trials and then cross-validating the decoder is
% cheating. Why? Implement the honest version: choose them inside each
% training fold.
% # *Lasso*: |fitclinear(..., 'Regularization', 'lasso')| penalises the
% absolute size of the weights and sets many of them exactly to 0. Decode
% the outcome from all 141 neurons with lasso: which neurons keep a weight?
% Is neuron 60 among them?
% # *Other decoders*: replace logistic regression with an SVM (|fitcsvm|)
% or LDA (|fitcdiscr|). Does it matter?
% # *Other session*: decode the outcome in |data/OtherSession| (47
% neurons; convert the files with |stmtx2cell| and |trialsSync2table|).
% Compare the accuracy with the neuron-dropping curve of section 4.3 at
% about 47 neurons.
% # *Reward history, honestly*: repeat section 5.2 for the window 0.6 s
% before the OUTCOME (instead of before the cue), with Spearman
% correlations (|corr(..., 'Type', 'Spearman')|). How many neurons survive
% with the pseudo-session null?
% # *bootci*: re-plot the PSTH of neuron 60 aligned to the outcome (Lesson
% 7, section 2.2) with 95 % bootstrap confidence intervals instead of the
% SEM: |ci = bootci(1000, @mean, trialRates)| gives a 2 x nBins matrix.
% # *Spike-time jitter*: for the pair 24 -> 26 of Lesson 7, count the
% spikes of 26 that fall 1-4 ms after a spike of 24. Build a null by
% jittering the spikes of 26 by +/- 5 ms (500 times). Is the peak real?
% Hint: |s26j = s26 + (rand(size(s26))*2 - 1) * 0.005|.
% # *Bootstrap a curve*: 95 % bootstrap CI of the neuron-dropping curve
% (section 4.3) at 10 neurons, resampling trials. Why is resampling trials
% inside a cross-validation tricky? (the same trial may end up in the
% training and in the test set)
% # *Decode the block* (3 classes) with |fitcecoc|. What is chance level?
% # *PCA on single trials*: project single trials onto the PCs of section 6
% (see "PCA by hand" in Going further). Are rewarded and unrewarded trials
% separable trial by trial?

%% GOING FURTHER (optional)
% Extra material for those who want more, or to practise at home. Nothing
% here is needed for the next lesson. Run section 6 first: these sections
% use its binned spike counts and its PCA.

%% When is the information there? Time-resolved decoding (optional)
% Slide a 200-ms window along the trial (aligned to the outcome) and
% decode in each window. The shaded band is the 95 % range of a
% shuffled-label null. (Only 10 shuffles per window to keep it fast: enough
% to sketch the null, not for a p-value. Testing every window also needs a
% correction across time, e.g. a cluster-based permutation test.)
%
% It uses the binned counts |cntBins(trial, bin, neuron)| of section 6.
% |winCnt(:, b, :)| takes one time window for all trials and neurons;
% |squeeze| removes the dimension of size 1, giving a trials x neurons
% matrix again. This takes about a minute.
rng(10)
winCnt = cntBins(:, 1:end-1, :) + cntBins(:, 2:end, :);     % 200-ms windows, 100-ms steps
tCenters = edges(2:end-1);
nT = numel(tCenters);
accT = zeros(1, nT); nullT = zeros(10, nT);
for b = 1:nT
    Xb = squeeze(winCnt(:, b, :));
    accT(b) = decodeCV(Xb, isRewarded, 5, 1e-2);
    for i = 1:10
        nullT(i, b) = decodeCV(Xb, isRewarded(randperm(nTrials)), 5, 1e-2);
    end
end
[accMax, iMax] = max(accT);
fprintf('Before the outcome: mean %.2f; peak %.2f at %.1f s after the outcome\n', ...
    mean(accT(tCenters < 0)), accMax, tCenters(iMax));
figure; hold on
fill([tCenters fliplr(tCenters)], [prctile(nullT, 2.5) fliplr(prctile(nullT, 97.5))], ...
    [0.8 0.8 0.8], 'EdgeColor', 'none')
plot(tCenters, accT, 'r', 'LineWidth', 2)
xline(0, 'k--', 'outcome'); yline(0.5, 'k:')
xlabel('Time from outcome (s)'); ylabel('Balanced accuracy')
title('Decoding reward over time')

%% FOR YOU!! - L9-X.1 (optional): choice versus reward over time
% Using |winCnt|, decode the *choice* over time (block-2 trials only, |b2|
% as in L9-E.3). Plot it together with the reward curve. Which information
% appears first, and does that make sense? Hint: copy the loop above and
% use |squeeze(winCnt(b2, b, :))| and |V.ChoseGamble(b2)| (new names - do
% not overwrite |isRewarded|).

% >>> YOUR CODE HERE <<<

%% PCA by hand (optional)
% The outputs of |pca| (section 6.1) are linked by simple matrix
% operations:
%
% * The scores are the centred data times the loadings:
% |score = Mz * coeff| (|Mz| is already centred).
% * Keeping only the first k PCs and multiplying back,
% |score(:, 1:k) * coeff(:, 1:k)'|, *reconstructs* the data approximately.
% The reconstructed variance is |sum(explained(1:k))|.
% * New data (for example single trials, see the homework) are projected
% onto the same PCs with the same formula, after the same centring and
% scaling.
scoreByHand = Mz * coeff;
fprintf('score by hand vs pca: largest difference %.1e\n', max(abs(scoreByHand(:) - score(:))));
kList = [1 2 3 5 10 20];
recVar = zeros(size(kList));
for i = 1:numel(kList)
    Mrec = score(:, 1:kList(i)) * coeff(:, 1:kList(i))';   % reconstruction from kList(i) PCs
    recVar(i) = 100 * (1 - sum((Mz(:) - Mrec(:)).^2) / sum(Mz(:).^2));
end
figure
plot(kList, recVar, 'o', 'MarkerSize', 8, 'LineWidth', 1.5); hold on
plot(1:20, cumsum(explained(1:20)), 'k-')
xlabel('Number of PCs kept'); ylabel('% variance'); ylim([0 100])
legend('reconstructed from k PCs', 'cumsum(explained)', 'Location', 'southeast')
title('A few PCs reconstruct most of the population activity')
