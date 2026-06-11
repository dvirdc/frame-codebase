// Qt Installer Framework control script: drive the Lattice Radiant installer
// through a silent, unattended install. Run via:
//   xvfb-run <installer> --script install.qs
// It accepts the license, sets the target dir, and clicks through every page.

function Controller() {
    installer.autoRejectMessageBoxes();
    installer.setMessageBoxAutomaticAnswer("OverwriteTargetDirectory", QMessageBox.Yes);
    installer.setMessageBoxAutomaticAnswer("installationError", QMessageBox.Ignore);
    installer.setMessageBoxAutomaticAnswer("installationErrorWithRetry", QMessageBox.Ignore);
    installer.setMessageBoxAutomaticAnswer("stopProcessesForUpdates", QMessageBox.Ignore);
    installer.setMessageBoxAutomaticAnswer("cancelInstallation", QMessageBox.No);
    installer.installationFinished.connect(function() {
        gui.clickButton(buttons.NextButton);
    });
}

function next(delay) { gui.clickButton(buttons.NextButton, delay || 1000); }

Controller.prototype.WelcomePageCallback = function() {
    // Welcome page can take a moment to enable Next.
    gui.clickButton(buttons.NextButton, 8000);
};
Controller.prototype.CredentialsPageCallback = function() { next(); };
Controller.prototype.IntroductionPageCallback = function() { next(); };

Controller.prototype.TargetDirectoryPageCallback = function() {
    var w = gui.currentPageWidget();
    if (w != null && w.TargetDirectoryLineEdit != null) {
        w.TargetDirectoryLineEdit.setText("/opt/lscc/radiant/2023.2");
    }
    next();
};

Controller.prototype.ComponentSelectionPageCallback = function() {
    // Keep the default component set.
    next();
};

Controller.prototype.LicenseAgreementPageCallback = function() {
    var w = gui.currentPageWidget();
    if (w != null) {
        if (w.AcceptLicenseRadioButton != null) w.AcceptLicenseRadioButton.setChecked(true);
        if (w.AcceptLicenseCheckBox != null) w.AcceptLicenseCheckBox.setChecked(true);
    }
    next();
};

// Some installers label this page differently.
Controller.prototype.LicenseCheckPageCallback = function() { next(); };
Controller.prototype.StartMenuDirectoryPageCallback = function() { next(); };

Controller.prototype.ReadyForInstallationPageCallback = function() {
    // The proceed button is mapped to NextButton (labelled "Install").
    gui.clickButton(buttons.NextButton);
};

Controller.prototype.PerformInstallationPageCallback = function() {
    // Installation runs here; wait for installationFinished (handled above).
};

Controller.prototype.FinishedPageCallback = function() {
    var w = gui.currentPageWidget();
    if (w != null && w.RunItCheckBox != null) w.RunItCheckBox.setChecked(false);
    gui.clickButton(buttons.FinishButton);
};
