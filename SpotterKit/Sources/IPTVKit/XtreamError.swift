import SpotterModels

/// Xtream failures are reported as `SourceProblem`, whose copy never contains URLs or credentials.
public typealias XtreamError = SourceProblem
