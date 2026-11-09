import '../../../../model/verification_models.dart';

enum FlowStep {
  loading,
  enrollment,
  scanner,
  eyesOpen,
  eyesClosed,
  facePhoto,
  livenessPending,
  actionPhoto,
  evidencePending,
  finished,
}

class VerificationState {
  const VerificationState({
    required this.step,
    this.busy = false,
    this.message,
    this.challenge,
    this.rejectedPhotos = 0,
  });

  final FlowStep step;
  final bool busy;
  final String? message;
  final ClaimedChallenge? challenge;
  final int rejectedPhotos;
}
