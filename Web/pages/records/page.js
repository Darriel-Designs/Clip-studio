// The menu's Library row (today's page key 'records'). Today that row opens the Library on the view last used (Clip-Home.ps1 Get-LibraryView: All clips the first
// time). Both views are the one 'library' page (Web\pages\library), so this page only hands over to it. It shows nothing of its own.
(function () {
  'use strict';
  ClipStudio.registerPage('records', {
    mount: function (root, api) { this._api = api; },
    enter: function () { this._api.navigate('library', { view: 'last' }); return null; },
    leave: function () { },
    menuStop: function () { return null; }
  });
})();
