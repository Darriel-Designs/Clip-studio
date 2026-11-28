// Who does what (Clip-Seats.ps1) is a view of the Settings page in the web build. This page only hands over to it, so that api.navigate('seats') (the shell lights the
// Settings row for it) and an address with ?page=seats land on that view. Nothing is drawn here.
(function () {
  'use strict';
  ClipStudio.registerPage('seats', {
    mount: function (root, api) { this.api = api; },
    enter: function () { var api = this.api; setTimeout(function () { api.navigate('settings', { view: 'seats' }); }, 0); },
    leave: function () { },
    menuStop: function () { return null; }
  });
})();
