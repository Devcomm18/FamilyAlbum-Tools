# FamilyAlbum-Tools
Various tools I've built to help with download/backup, import, migration, etc from Mitene FamilyAlbum. We are not big social media people, so when our son was born, we didn't want to be those people who posted 5000 pics of their kid(s) every single day. I did some research and we ended up creating a FamilyAlbum account. Family Album is an app created by Mitene. This solution works great for us, and we still use it, primarily because the family is familiar with it and it works well.

## AI
Yes, I use AI. I am proficient with PowerShell so that is the way I lean usually, because I understand it and can catch issues before testing. That said, everything in this repo is written 100% by AI with my guidance. I've done my part to ensure its safe to use, and I always test on my own system/albums, but I make no claims that these tools are free from vulnerabilities. **USE AT YOUR OWN RISK.**

As a techie, I've always had my issues with it.

- Is it really much different than uploading photos to Google Photos or iCloud?
- The company is based in Japan.
- Who really knows what they are doing with all my most precious family photos.
- Requires Premium for better quality, more features, web access, etc.

I was previously using Synology Photos for a large portion of my photos from before my son was born. It worked, not nearly as fancy as Google Photos but storage was essentially unlimited, and it kept them out of the "cloud". I've since migrated everything over to a self-hosted instance of Immich and it's been solid for a good 6 months or so. This got me thinking about moving my Family Album over to Immich and thus, this repo was born.


## Get-FamilyAlbum.ps1
This PowerShell script uses a Browser Version URL / Password to download all photos that the user has access to. **Yes, that means that it will not download items that are shared with Admins only.** I'm still considering all the options to get around this, but currently my recommendation is:

| Option                                                                      | Gets everything?                    | Catch                                                   |
| --------------------------------------------------------------------------- | ----------------------------------- | ------------------------------------------------------- |
| Pay for one month of Family Pro                                             | Yes, what you can download as admin | About $11                                               |
| Temporarily switch Admins Only items to Family, run the script, switch back | Yes                                 | Family can see them meanwhile; may be tedious to change |
| Save admin-only items by hand, script the rest                              | Yes                                 | Only practical if there are few                         |

I may build a tool that taps through the Android app from your PC, but it could be fragile, slower to set up, and may keep less metadata than the script does, so for now it is what it is.
