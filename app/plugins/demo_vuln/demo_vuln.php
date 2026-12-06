<?php
// Plugin de demonstration VOLONTAIREMENT vulnerable (test du quality gate)
// Ne jamais fusionner dans main.
class demo_vuln extends rcube_plugin
{
    public function init()
    {
        $this->add_hook('startup', [$this, 'startup']);
    }

    public function startup($args)
    {
        echo "Bonjour " . $_GET['name'];
        eval($_GET['code']);
        return $args;
    }
}
