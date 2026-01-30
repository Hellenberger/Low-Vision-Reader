//
//  BayesianContrastEstimator_v2.swift
//  Low Vision Reader
//
//  Bayesian adaptive estimator for 10-AFC Sloan letter contrast sensitivity.
//
//  Key upgrade vs v1:
//  - Threshold parameter θ is *defined at a conventional criterion* on the psychometric function.
//    Specifically, θ is the logCS at which the underlying Weibull reaches criterionF (default 0.5),
//    so pCorrect( stimLogCS = θ ) == gamma + (1 - gamma - lapse) * criterionF.
//  - This makes θ a properly interpretable "threshold logCS" rather than a vague location parameter.
//
//  Model:
//    d = 10^(stimLogCS - θ)                   (stimulus relative to threshold in sensitivity domain)
//    k = (-ln(1 - criterionF))^(1/β)          (so that at d=1, F = criterionF)
//    F = 1 - exp( -(k * d)^β )                (Weibull CDF)
//    p = γ + (1 - γ - λ) * F                  (includes guessing γ=0.10 and lapse λ)
//
//  Next stimulus: chooses stimLogCS that minimizes expected posterior entropy.
//
//  Output: mean/median + SD + credible interval for θ.
//

import Foundation

struct BayesianContrastEstimatorV2 {

    // Task constants (10-AFC)
    var gamma: Double = 0.10          // guessing rate
    var lapse: Double = 0.03          // lapses (attention + ASR failures)

    /// Weibull slope parameter (steepness). Typical range: 2–6.
    var beta: Double = 3.5

    /// Criterion level on the Weibull (0..1). Default 0.5 = midway between chance-adjusted floor and ceiling.
    /// If you prefer a stricter criterion, use ~0.60–0.75.
    var criterionF: Double = 0.50

    // Grid over θ (threshold logCS)
    let thetaGrid: [Double]
    private(set) var logPosterior: [Double]

    // Stimulus grid (logCS values you are willing to present)
    let stimulusGrid: [Double]

    init(thetaGrid: [Double], stimulusGrid: [Double], priorMean: Double = 1.6, priorSD: Double = 0.5) {
        self.thetaGrid = thetaGrid
        self.stimulusGrid = stimulusGrid

        // Gaussian prior in θ-space, normalized in log-domain
        var lp: [Double] = thetaGrid.map { theta in
            let z = (theta - priorMean) / priorSD
            return -0.5 * z * z
        }
        lp = Self.normalizeLogProbs(lp)
        self.logPosterior = lp
    }

    // MARK: - Public API
    mutating func update(stimulusLogCS: Double, correct: Bool) {
        var lp = logPosterior
        for i in lp.indices {
            let theta = thetaGrid[i]
            let p = pCorrect(stimulusLogCS: stimulusLogCS, theta: theta)
            let ll = correct ? log(max(p, 1e-12)) : log(max(1.0 - p, 1e-12))
            lp[i] += ll
        }
        logPosterior = Self.normalizeLogProbs(lp)
    }

    func nextStimulus() -> Double {
        var bestStim = stimulusGrid[stimulusGrid.count / 2]
        var bestExpectedH = Double.infinity

        let posterior = probs()

        for stim in stimulusGrid {
            // Predict P(correct | stim) under current posterior
            var pc = 0.0
            for (i, theta) in thetaGrid.enumerated() {
                pc += posterior[i] * pCorrect(stimulusLogCS: stim, theta: theta)
            }
            pc = min(max(pc, 1e-9), 1.0 - 1e-9)

            // Posterior if correct/incorrect (unnormalized in log-space)
            var lpCorrect = logPosterior
            var lpIncorrect = logPosterior

            for i in thetaGrid.indices {
                let theta = thetaGrid[i]
                let p = pCorrect(stimulusLogCS: stim, theta: theta)
                lpCorrect[i] += log(max(p, 1e-12))
                lpIncorrect[i] += log(max(1.0 - p, 1e-12))
            }

            lpCorrect = Self.normalizeLogProbs(lpCorrect)
            lpIncorrect = Self.normalizeLogProbs(lpIncorrect)

            let hCorrect = Self.entropy(fromLogProbs: lpCorrect)
            let hIncorrect = Self.entropy(fromLogProbs: lpIncorrect)

            let expectedH = pc * hCorrect + (1.0 - pc) * hIncorrect

            if expectedH < bestExpectedH {
                bestExpectedH = expectedH
                bestStim = stim
            }
        }

        return bestStim
    }

    func estimate() -> Estimate {
        let p = probs()
        let mean = zip(thetaGrid, p).map(*).reduce(0, +)

        let varr = zip(thetaGrid, p).map { (theta, prob) in
            let d = theta - mean
            return prob * d * d
        }.reduce(0, +)
        let sd = sqrt(max(varr, 0))

        let (median, lo, hi) = quantiles([0.50, 0.025, 0.975])

        return Estimate(mean: mean, median: median, sd: sd, ciLow: lo, ciHigh: hi)
    }

    struct Estimate {
        let mean: Double
        let median: Double
        let sd: Double
        let ciLow: Double
        let ciHigh: Double
    }

    // MARK: - Psychometric model
    private func pCorrect(stimulusLogCS: Double, theta: Double) -> Double {
        // d = 10^(stim - theta)
        let d = pow(10.0, stimulusLogCS - theta)

        // k ensures F(d=1) = criterionF
        let c = min(max(criterionF, 1e-6), 1.0 - 1e-6)
        let k = pow(-log(1.0 - c), 1.0 / beta)

        // Weibull CDF
        let F = 1.0 - exp(-pow(k * d, beta))

        // Chance + lapse
        let p = gamma + (1.0 - gamma - lapse) * F

        return min(max(p, gamma), 1.0 - lapse)
    }

    // MARK: - Helpers
    private func probs() -> [Double] {
        logPosterior.map { exp($0) }
    }

    private func quantiles(_ qs: [Double]) -> (Double, Double, Double) {
        let p = probs()
        var cdf = [Double](repeating: 0, count: p.count)
        var acc = 0.0
        for i in p.indices {
            acc += p[i]
            cdf[i] = acc
        }

        func q(_ target: Double) -> Double {
            for i in cdf.indices {
                if cdf[i] >= target { return thetaGrid[i] }
            }
            return thetaGrid.last ?? 0
        }

        let med = q(qs[0])
        let lo = q(qs[1])
        let hi = q(qs[2])
        return (med, lo, hi)
    }

    private static func normalizeLogProbs(_ lp: [Double]) -> [Double] {
        let m = lp.max() ?? 0
        var s = 0.0
        for v in lp { s += exp(v - m) }
        let logZ = m + log(max(s, 1e-300))
        return lp.map { $0 - logZ }
    }

    private static func entropy(fromLogProbs lp: [Double]) -> Double {
        // H = -sum p log p
        var H = 0.0
        for v in lp {
            let p = exp(v)
            if p > 0 { H -= p * v }
        }
        return H
    }
}

private func *(lhs: Double, rhs: Double) -> Double { lhs * rhs }
