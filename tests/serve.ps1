# Serves only the files the test page needs, on localhost.
$root = Split-Path $PSScriptRoot
$files = @{
    '/tests/' = 'tests\index.html'; '/tests/test.lua' = 'tests\test.lua'
    '/VendingMachine/Shop.lua' = 'VendingMachine\Shop.lua'
    '/VendingMachine/Chat.lua' = 'VendingMachine\Chat.lua'
    '/VendingMachine/Options.lua' = 'VendingMachine\Options.lua'
    '/VendingMachine/Data.lua' = 'VendingMachine\Data.lua'; '/VendingMachine/Core.lua' = 'VendingMachine\Core.lua'
}
foreach ($f in 'Data', 'Chat', 'Core', 'Options', 'Shop') { $files["/test-version/VendingMachine/$f.lua"] = "test-version\VendingMachine\$f.lua" }
$server = New-Object System.Net.HttpListener
$server.Prefixes.Add('http://localhost:8731/')
$server.Start()
Write-Output 'listening on 8731'
while ($true) {
    $c = $server.GetContext()
    $path = $c.Request.Url.AbsolutePath
    if ($path -eq '/') { $path = '/tests/' }
    if ($files[$path]) {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $root $files[$path]))
        $c.Response.ContentType = if ($path -eq '/tests/') { 'text/html; charset=utf-8' } else { 'text/plain; charset=utf-8' }
        $c.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } else { $c.Response.StatusCode = 404 }
    $c.Response.Close()
}
