/// The Home tab's page, as the shell imports it.
///
/// App Update 1.4 made the Living Magazine the production Home; the
/// development preview this file held became the Home Experience setting
/// (`home_experience/home_experience.dart`). This export keeps the
/// protected shell's import unchanged.
library;

export '../home_experience/home_experience.dart' show HomeDestination;
